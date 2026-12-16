export function isNoChangesResponse(status, body) {
  return status === 400 && /\bno changes\b|\bhas not been changed\b/i.test(body);
}
