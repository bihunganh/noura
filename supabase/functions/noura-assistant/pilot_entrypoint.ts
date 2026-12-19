// Candidate only. Deploy as an explicitly reviewed DEV entrypoint.
import { runtimeHandler } from './runtime.mjs';

Deno.serve(runtimeHandler((name: string) => Deno.env.get(name), fetch));
