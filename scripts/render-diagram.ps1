param(
  [Parameter(Mandatory)][string]$Svg,
  [Parameter(Mandatory)][string]$Png,
  [int]$Scale = 2
)
# Renders the small SVG subset used by docs/architecture-diagram.svg (rect, text, path with M/H/V,
# nested groups) to a PNG with GDI+. No browser or Office needed.
Add-Type -AssemblyName System.Drawing

[xml]$doc = Get-Content -Raw -Encoding UTF8 $Svg
$root = $doc.DocumentElement
$vb = ($root.GetAttribute('viewBox') -split '\s+') | ForEach-Object { [double]$_ }
$bmp = New-Object System.Drawing.Bitmap ([int]($vb[2] * $Scale)), ([int]($vb[3] * $Scale))
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias
$g.ScaleTransform($Scale, $Scale)
$g.Clear([System.Drawing.Color]::White)

function Get-Color([string]$v) {
  if (-not $v -or $v -eq 'none') { return $null }
  return [System.Drawing.ColorTranslator]::FromHtml($v)
}

function New-Pen($s) {
  $c = Get-Color $s['stroke']
  if (-not $c) { return $null }
  $w = [single][double]$s['stroke-width']
  $pen = New-Object System.Drawing.Pen $c, $w
  $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
  if ($s['stroke-dasharray']) {
    $d = $s['stroke-dasharray'] -split '[ ,]+' | ForEach-Object { [single]([double]$_ / $w) }
    $pen.DashPattern = [single[]]$d
  }
  return $pen
}

function Get-RoundedPath($x, $y, $w, $h, $r) {
  $p = New-Object System.Drawing.Drawing2D.GraphicsPath
  if ($r -le 0) { $p.AddRectangle((New-Object System.Drawing.RectangleF $x, $y, $w, $h)); return $p }
  $d = $r * 2
  $p.AddArc($x, $y, $d, $d, 180, 90)
  $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
  $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
  $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
  $p.CloseFigure()
  return $p
}

function Draw-Node($node, $style) {
  $s = $style.Clone()
  foreach ($a in 'fill', 'stroke', 'stroke-width', 'font-size', 'text-anchor', 'font-weight', 'stroke-dasharray', 'marker-end') {
    if ($node.HasAttribute($a)) { $s[$a] = $node.GetAttribute($a) }
  }
  switch ($node.LocalName) {
    { $_ -in 'svg', 'g' } {
      foreach ($c in $node.ChildNodes) {
        if ($c.NodeType -eq 'Element' -and $c.LocalName -ne 'defs') { Draw-Node $c $s }
      }
    }
    'rect' {
      $rx = if ($node.HasAttribute('rx')) { [double]$node.GetAttribute('rx') } else { 0 }
      $path = Get-RoundedPath ([double]$node.x) ([double]$node.y) ([double]$node.width) ([double]$node.height) $rx
      $fill = Get-Color $s['fill']
      if ($fill) { $g.FillPath((New-Object System.Drawing.SolidBrush $fill), $path) }
      $pen = New-Pen $s
      if ($pen) { $g.DrawPath($pen, $path) }
    }
    'path' {
      $pts = New-Object 'System.Collections.Generic.List[System.Drawing.PointF]'
      $cx = 0.0; $cy = 0.0
      $tokens = [regex]::Matches($node.GetAttribute('d'), '[MHVL]|-?\d+(?:\.\d+)?') | ForEach-Object { $_.Value }
      $i = 0
      while ($i -lt $tokens.Count) {
        switch ($tokens[$i]) {
          'M' { $cx = [double]$tokens[$i + 1]; $cy = [double]$tokens[$i + 2]; $i += 3 }
          'L' { $cx = [double]$tokens[$i + 1]; $cy = [double]$tokens[$i + 2]; $i += 3 }
          'H' { $cx = [double]$tokens[$i + 1]; $i += 2 }
          'V' { $cy = [double]$tokens[$i + 1]; $i += 2 }
          default { $i += 1; continue }
        }
        $pts.Add((New-Object System.Drawing.PointF ([single]$cx), ([single]$cy)))
      }
      $pen = New-Pen $s
      if ($pen -and $pts.Count -ge 2) {
        $g.DrawLines($pen, $pts.ToArray())
        if ($s['marker-end']) {
          $a = $pts[$pts.Count - 2]; $b = $pts[$pts.Count - 1]
          $len = [math]::Sqrt([math]::Pow($b.X - $a.X, 2) + [math]::Pow($b.Y - $a.Y, 2))
          if ($len -gt 0) {
            $ux = ($b.X - $a.X) / $len; $uy = ($b.Y - $a.Y) / $len
            $size = 11.0; $half = 5.0
            $bx = $b.X - $ux * $size; $by = $b.Y - $uy * $size
            $tri = @(
              (New-Object System.Drawing.PointF ([single]$b.X), ([single]$b.Y)),
              (New-Object System.Drawing.PointF ([single]($bx - $uy * $half)), ([single]($by + $ux * $half))),
              (New-Object System.Drawing.PointF ([single]($bx + $uy * $half)), ([single]($by - $ux * $half)))
            )
            $g.FillPolygon((New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml('#37474f'))), [System.Drawing.PointF[]]$tri)
          }
        }
      }
    }
    'text' {
      $size = [single][double]$s['font-size']
      $style = if ($s['font-weight'] -eq 'bold') { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
      $font = New-Object System.Drawing.Font 'Arial', $size, $style, ([System.Drawing.GraphicsUnit]::Pixel)
      $sf = [System.Drawing.StringFormat]::GenericTypographic
      $text = $node.InnerText
      $width = $g.MeasureString($text, $font, 10000, $sf).Width
      $x = [double]$node.x
      if ($s['text-anchor'] -eq 'middle') { $x -= $width / 2 }
      $fam = $font.FontFamily
      $ascent = $fam.GetCellAscent($style) * $size / $fam.GetEmHeight($style)
      $y = [double]$node.y - $ascent
      $color = Get-Color $s['fill']
      if (-not $color) { $color = [System.Drawing.Color]::Black }
      $g.DrawString($text, $font, (New-Object System.Drawing.SolidBrush $color), [single]$x, [single]$y, $sf)
    }
  }
}

$base = @{ 'fill' = '#000000'; 'stroke' = 'none'; 'stroke-width' = '1'; 'font-size' = '13'; 'text-anchor' = 'start'; 'font-weight' = 'normal' }
Draw-Node $root $base
$bmp.Save($Png, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
"Wrote $Png"
