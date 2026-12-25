export async function onRequestPost(context) {
  const request = context.request;
  const origin = request.headers.get("Origin");
  const allowed = (context.env.PAGES_ALLOWED_ORIGIN || "").split(",").map(v => v.trim()).filter(Boolean);
  if (origin && allowed.length && !allowed.includes(origin)) {
    return json({ ok: false, error: "Origin is not allowed" }, 403);
  }

  const account = context.env.TENDERLY_ACCOUNT;
  const project = context.env.TENDERLY_PROJECT;
  const accessKey = context.env.TENDERLY_ACCESS_KEY;
  if (!account || !project || !accessKey) {
    return json({ ok: false, error: "Tenderly simulation service is not configured" }, 503);
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return json({ ok: false, error: "Invalid JSON" }, 400);
  }

  if (body.chainId !== 1 || body.to !== null || body.value !== "0x0" ||
      typeof body.data !== "string" || !/^0x[0-9a-f]+$/i.test(body.data)) {
    return json({ ok: false, error: "Only a zero-value Ethereum Mainnet creation payload is accepted" }, 400);
  }

  const payload = {
    network_id: "1",
    from: body.from,
    to: body.to,
    value: "0",
    data: body.data,
    save: false,
    save_if_fails: false
  };

  const response = await fetch(`https://api.tenderly.co/api/v1/account/${encodeURIComponent(account)}/project/${encodeURIComponent(project)}/simulate`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "X-Access-Key": accessKey
    },
    body: JSON.stringify(payload)
  });

  const result = await response.text();
  let parsed;
  try { parsed = JSON.parse(result); } catch { parsed = { raw: result }; }
  if (!response.ok) {
    return json({ ok: false, error: "Tenderly rejected the simulation" }, 502);
  }

  const transaction = parsed.transaction || parsed.simulation?.transaction || parsed;
  const status = transaction.status;
  const error = transaction.error;
  const reverted = status === false || Boolean(error);
  return json({
    ok: !reverted,
    reverted,
    error: reverted ? (error?.message || "Transaction reverted") : null,
    gasUsed: transaction.gas_used ?? null,
    transactionHash: transaction.hash ?? null
  });
}

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff"
    }
  });
}
