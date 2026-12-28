import {createHash} from 'node:crypto';
export function canonicalize(v) {
 if(v===null || typeof v==='boolean' || typeof v==='string') return v;
 if(typeof v==='number' && Number.isSafeInteger(v)) return v;
 if(Array.isArray(v)) return v.map(canonicalize);
 if(v && Object.getPrototypeOf(v)===Object.prototype) return Object.fromEntries(Object.keys(v).sort().map(k=>[k,canonicalize(v[k])]));
 throw Error('FAIL_CLOSED: canonical value');
}
export const sha256Canonical=v=>createHash('sha256').update(JSON.stringify(canonicalize(v))).digest('hex');
