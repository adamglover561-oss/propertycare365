import { customerHandler } from '../shared/core.mjs';
import { readConfiguration, dependencies } from '../shared/runtime.ts';

// Each request gets its own Supabase auth context. Never share a caller JWT.
Deno.serve(async request=>{
  const configuration=readConfiguration();
  return await customerHandler(dependencies(configuration),configuration)(request);
});
