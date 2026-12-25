export async function onRequestPost() {
  return new Response(JSON.stringify({
    ok: false,
    error: "Simulation unavailable: an authenticated backend has not been configured"
  }), {
    status: 503,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff"
    }
  });
}
