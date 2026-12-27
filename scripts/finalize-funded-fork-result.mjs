import {existsSync, readFileSync, writeFileSync} from 'node:fs';

const resultPath = 'funded-fork-result.json';
const logPath = 'funded-fork-execution.log';
const exitCode = Number(process.argv[2] || '1');
const log = (existsSync(logPath) ? readFileSync(logPath, 'utf8') : '')
  .replace(/\u001b\[[0-9;]*m/g, '');
const suiteSummaries = [...log.matchAll(/Suite result: (?:ok|FAILED)\. (\d+) passed; (\d+) failed; (\d+) skipped/g)];
const totals = suiteSummaries.reduce((sum, match) => ({
  passed: sum.passed + Number(match[1]),
  failed: sum.failed + Number(match[2]),
  skipped: sum.skipped + Number(match[3])
}), {passed: 0, failed: 0, skipped: 0});
const executionBlocked = log.includes('Funded Mainnet fork was not executed: MAINNET_RPC_URL is unavailable.')
  || log.includes('Funded Mainnet fork not executed:');

const result = existsSync(resultPath)
  ? JSON.parse(readFileSync(resultPath, 'utf8'))
  : {
      simulationOnly: true,
      realFundingVerified: false,
      financialHold: true,
      forkBlockNumber: 26706000,
      chainId: 1,
      solcVersion: '0.8.26',
      originalPayloadSha256: '6435afc798d47daa60c9d33f932055c2c5a3faa955705c51825f2c81375d61df'
    };

result.testStatus = executionBlocked
  ? 'BLOCKED'
  : exitCode === 0 && totals.passed > 0 && totals.failed === 0
    ? 'PASS'
    : 'FAIL';
result.gitCommit = process.env.GITHUB_SHA || result.gitCommit || 'local';
result.githubActionsRunId = process.env.GITHUB_RUN_ID || result.githubActionsRunId || 'local';
result.sourceCompilationMatch = process.env.EWB_ATOMIC_SOURCE_MATCH || 'not-checked';
result.passedTestCount = totals.passed;
result.failedTestCount = totals.failed;
result.skippedTestCount = totals.skipped;
result.simulationOnly = true;
result.realFundingVerified = false;
result.financialHold = true;

writeFileSync(resultPath, `${JSON.stringify(result, null, 2)}\n`);
console.log(`Funded fork result: ${result.testStatus}; ${totals.passed} passed, ${totals.failed} failed, ${totals.skipped} skipped`);
