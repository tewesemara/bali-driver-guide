import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';

const root = new URL('../supabase/functions/', import.meta.url);
const {requestSite} = await import(new URL('_shared/site.ts', root));
const origins = [
  ['https://driver.kingdombali.com', true],
  ['https://tewesemara.github.io', true],
  ['https://untrusted.example', false],
];
const slugs = ['admin-owner-invite', 'admin-owner-manage', 'driver-onboarding', 'partner-onboarding'];

for (const slug of slugs) {
  const source = (await readFile(new URL(slug+'/index.ts', root), 'utf8'))
    .replace(/^import .*;$/gm, '');
  let handler;
  const Deno = {
    serve: (callback) => { handler = callback; },
    env: {get: () => 'local-fixture'},
  };
  const createClient = () => ({
    auth: {getUser: async () => ({data:{user:null}, error:new Error('invalid token')})},
  });
  const compile = new Function('Deno', 'requestSite', 'createClient', stripTypeScriptTypes(source));
  compile(Deno, requestSite, createClient);
  for (const [origin, allowed] of origins) {
    const response = await handler(new Request('https://example.test/', {
      method:'OPTIONS', headers:{Origin:origin, 'Access-Control-Request-Headers':'authorization,apikey'},
    }));
    assert.equal(response.status, 204);
    assert.equal(response.headers.get('Access-Control-Allow-Origin'), allowed ? origin : null);
    assert.equal(response.headers.get('Vary'), 'Origin');
    assert.match(response.headers.get('Access-Control-Allow-Headers'), /authorization/);
    assert.match(response.headers.get('Access-Control-Allow-Methods'), /POST/);
  }
  for (const token of [null, 'invalid-token', 'expired-token-fixture']) {
    if (slug === 'driver-onboarding') continue;
    const headers = token ? {Authorization:'Bearer '+token} : {};
    const response = await handler(new Request('https://example.test/', {method:'POST',headers}));
    assert.equal(response.status, 401);
  }
  assert.equal((await handler(new Request('https://example.test/'))).status, 405);
  console.log(slug+' preflight and request validation passed');
}
