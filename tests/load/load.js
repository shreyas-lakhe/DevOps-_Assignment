// k6 load profiles for the 150 req/s baseline and the 15x (2,250 req/s) peak.
//
// Usage:
//   BASE_URL=https://api.example.com PROFILE=peak k6 run tests/load/load.js
//
// PROFILE: baseline (10m) | peak (15x ramp in 2m, hold 10m, ramp down) | deploy (150 req/s for 20m,
// run a rollout meanwhile; any error fails the run).
// API_PATH defaults to /readyz because the real API routes are not known; point it at a real route.
// JOB_PATH, if set, adds 20,000 job-enqueue requests per hour (POST, JSON body from JOB_BODY).
import http from "k6/http";
import { check } from "k6";

const BASE_URL = __ENV.BASE_URL;
const API_PATH = __ENV.API_PATH || "/readyz";
const JOB_PATH = __ENV.JOB_PATH || "";
const PROFILE = __ENV.PROFILE || "baseline";

const BASELINE = 150;
const PEAK = BASELINE * 15;

const api = {
  baseline: {
    executor: "constant-arrival-rate",
    rate: BASELINE,
    timeUnit: "1s",
    duration: "10m",
    preAllocatedVUs: 100,
    maxVUs: 500,
  },
  peak: {
    executor: "ramping-arrival-rate",
    startRate: BASELINE,
    timeUnit: "1s",
    preAllocatedVUs: 500,
    maxVUs: 4000,
    stages: [
      { target: BASELINE, duration: "3m" },
      { target: PEAK, duration: "2m" },
      { target: PEAK, duration: "10m" },
      { target: BASELINE, duration: "2m" },
      { target: BASELINE, duration: "5m" },
    ],
  },
  deploy: {
    executor: "constant-arrival-rate",
    rate: BASELINE,
    timeUnit: "1s",
    duration: "20m",
    preAllocatedVUs: 100,
    maxVUs: 500,
  },
}[PROFILE];

if (!BASE_URL || !api) {
  throw new Error("Set BASE_URL and PROFILE=baseline|peak|deploy");
}

const scenarios = { api: { ...api, exec: "apiRequest" } };
if (JOB_PATH) {
  scenarios.jobs = {
    executor: "constant-arrival-rate",
    rate: 20000,
    timeUnit: "1h",
    duration: api.duration || "27m",
    preAllocatedVUs: 20,
    maxVUs: 100,
    exec: "enqueueJob",
  };
}

export const options = {
  scenarios,
  thresholds: {
    "http_req_duration{scenario:api}": ["p(95)<400"],
    http_req_failed: [PROFILE === "deploy" ? "rate==0" : "rate<0.001"],
  },
};

export function apiRequest() {
  const res = http.get(`${BASE_URL}${API_PATH}`);
  check(res, { "status is 200": (r) => r.status === 200 });
}

export function enqueueJob() {
  const body = __ENV.JOB_BODY || "{}";
  const res = http.post(`${BASE_URL}${JOB_PATH}`, body, { headers: { "Content-Type": "application/json" } });
  check(res, { "job accepted": (r) => r.status >= 200 && r.status < 300 });
}
