import { webhookHandler } from '../shared/core.mjs';
import { readConfiguration, dependencies } from '../shared/runtime.ts';

// Deploy verify_jwt=false; Stripe signature validation happens before any write.
Deno.serve(async request=>{
  const configuration=readConfiguration();
  return await webhookHandler(dependencies(configuration),configuration)(request);
});
