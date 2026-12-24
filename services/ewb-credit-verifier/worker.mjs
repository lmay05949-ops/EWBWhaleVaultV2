// Node.js 20+, install ethers v6 in the service environment.
// Read-only monitoring prototype. Never signs or submits evidence.
// Circle account authentication is NOT proof of independent funding.
import { JsonRpcProvider, Contract } from "ethers";
const env = process.env;
for (const key of ["MAINNET_RPC_URL","CIRCLE_API_KEY","EWB_GATE_ADDRESS"]) {
  if (!env[key]) throw new Error("Missing configuration: "+key);
}
const rpc = new JsonRpcProvider(env.MAINNET_RPC_URL);
const gate = new Contract(env.EWB_GATE_ADDRESS, [
  "function checks() view returns(bool,bool,bool)",
  "function gateOpen() view returns(bool)",
  "function activeCreditLimit() view returns(uint256)"
],rpc);
async function check() {
  try {
    if ((await rpc.getNetwork()).chainId !== 1n) throw new Error("Wrong chain");
    if (await rpc.getCode(env.EWB_GATE_ADDRESS) === "0x") throw new Error("Gate missing");
    const response = await fetch("https://api.circle.com/v1/configuration", {
      headers: { Authorization: "Bearer "+env.CIRCLE_API_KEY },
      signal: AbortSignal.timeout(10000)
    });
    if (!response.ok) throw new Error("Circle authentication unavailable");
    const blockTag = await rpc.getBlockNumber();
    const [circle,aave,independent] = await gate.checks({blockTag});
    const open = await gate.gateOpen({blockTag});
    const limit = await gate.activeCreditLimit({blockTag});
    // No automatic approval until a production evidence provider is implemented.
    console.log(JSON.stringify({blockTag,circleApiReachable:true,circle,aave,independent,onchainGateOpen:open,onchainLimit:limit.toString(),serviceApproval:false,reason:"Production funding evidence provider not configured"}));
  } catch {
    console.log(JSON.stringify({serviceApproval:false,reason:"Verification unavailable"}));
  }
}
do {
  await check();
  if (env.RUN_ONCE === "1") break;
  await new Promise(resolve=>setTimeout(resolve,60000));
} while(true);
