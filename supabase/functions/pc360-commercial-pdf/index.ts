import { validatePdf } from './validatePdf.ts';
import { handlePdf } from './upload.ts';

Deno.serve((request:Request)=>handlePdf(request, name=>Deno.env.get(name), fetch, validatePdf));
