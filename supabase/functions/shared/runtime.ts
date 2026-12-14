import { createClient } from 'npm:@supabase/supabase-js@2.57.4';
import Stripe from 'npm:stripe@23.3.0';
import { API_VERSION, PublicError } from './core.mjs';

const get=(name:string)=>Deno.env.get(name)||'';
export function readConfiguration() {
  const mode=get('PC360_STRIPE_LIVEMODE');
  return {
    projectUrl:get('SUPABASE_URL'),
    enabled:get('PC360_BILLING_ENABLED')==='true',
    sandboxBootstrap:get('PC360_BILLING_SANDBOX_BOOTSTRAP')==='true',
    sandboxVerified:get('PC360_BILLING_SANDBOX_VERIFIED')==='true',
    taxMode:get('PC360_BILLING_TAX_MODE'),
    accountId:get('PC360_STRIPE_ACCOUNT_ID'),
    livemode:mode==='true'?true:mode==='false'?false:null,
    secretKey:get('PC360_STRIPE_SECRET_KEY'),webhookSecret:get('PC360_STRIPE_WEBHOOK_SECRET'),
    productId:get('PC360_STRIPE_PRODUCT_ID'),portalConfiguration:get('PC360_STRIPE_PORTAL_CONFIGURATION_ID'),
    termsVersion:get('PC360_MEMBERSHIP_TERMS_VERSION'),termsUrl:get('PC360_MEMBERSHIP_TERMS_URL'),
  };
}
function result({data,error}:any) {
  if(error) {
    if(error.code==='42501') throw new PublicError(403,'manager_required','Manager access to this business is required.');
    const messages:Record<string,[string,string]>={
      'Checkout already in progress':['checkout_in_progress','A checkout is already in progress. Refresh membership status to continue it.'],
      'Subscription already exists':['subscription_exists','This business already has a subscription. Manage its billing instead.'],
      'Estimate changed':['estimate_changed','Your estimate changed. Refresh it before continuing.'],
      'Property quantities changed':['estimate_changed','Property quantities changed. Refresh the estimate before continuing.'],
      'Amount changed':['estimate_changed','Your estimate changed. Refresh it before continuing.'],
    };
    const known=messages[error.message];if(known) throw new PublicError(409,known[0],known[1]);
    throw new Error('Database operation unavailable');
  }
  return data;
}
const ref=(value:any)=>typeof value==='string'?value:value?.id||null;
export function dependencies(config:ReturnType<typeof readConfiguration>) {
  const url=config.projectUrl;
  const secrets=JSON.parse(get('SUPABASE_SECRET_KEYS')||'{}');
  const serviceKey=secrets.default||get('SUPABASE_SERVICE_ROLE_KEY');
  const anonymousKey=get('PC360_BILLING_PUBLISHABLE_KEY')||get('SUPABASE_ANON_KEY');
  const options={auth:{persistSession:false,autoRefreshToken:false}};
  const admin=createClient(url,serviceKey,options);
  let userClient:ReturnType<typeof createClient>|null=null;
  let stripeClient:Stripe|null=null;
  const stripe=()=>{
    if(!config.secretKey) throw new Error('Payments unavailable');
    return stripeClient ||= new Stripe(config.secretKey,{apiVersion:API_VERSION,httpClient:Stripe.createFetchHttpClient(),maxNetworkRetries:2,timeout:12000});
  };
  const rpc=async(name:string,args:Record<string,unknown>)=>result(await admin.rpc(name,args));
  return {
    now:()=>Date.now(),
    async authenticate(authorization:string|null) {
      if(!authorization?.startsWith('Bearer ')||authorization.length>8192) return null;
      userClient=createClient(url,anonymousKey,{...options,global:{headers:{Authorization:authorization}}});
      const {data,error}=await userClient.auth.getUser(authorization.slice(7));
      if(error) return null;
      return data.user;
    },
    async isManager(user:any,org:string) {
      if(!userClient) return false;
      const row=result(await userClient.from('pc360_business_members').select('role').eq('org_id',org).eq('user_id',user.id).eq('role','manager').maybeSingle());
      return row?.role==='manager';
    },
    async readQuote(_user:any,org:string) {
      if(!userClient) throw new PublicError(401,'sign_in_required','Sign in to continue.');
      const draft=result(await userClient.from('pc360_business_estimate_drafts').select('selections,updated_at').eq('org_id',org).maybeSingle());
      if(!draft) return null;
      const quote=result(await userClient.rpc('pc360_check_membership_estimate',{p_org:org}));
      return {...draft,quote};
    },
    async billing(org:string) { return result(await admin.from('pc360_business_billing_accounts').select('*').eq('org_id',org).maybeSingle()); },
    async attempt(request:string) {
      if(typeof request!=='string'||!/^[0-9a-f-]{36}$/i.test(request)) return null;
      return result(await admin.from('pc360_business_checkout_attempts').select('*').eq('id',request).maybeSingle());
    },
    async claimCheckout(attempt:any) {return await rpc('pc360_billing_claim_checkout',{p_attempt:attempt});},
    async attachSession(attempt:any,session:any) {
      return await rpc('pc360_billing_attach_session',{p_attempt:attempt.id,p_session:{id:session.id,status:session.status,customer:ref(session.customer),subscription:ref(session.subscription)}});
    },
    async markExpired(attempt:any,eventId:string) {return await rpc('pc360_billing_expire_attempt',{p_attempt:attempt.id,p_event_id:eventId});},
    async applyEvent(event:any) {return await rpc('pc360_billing_apply_event',{p_event:event});},
    async claimPortal(org:string,user:string,request:string,params:any) {return await rpc('pc360_billing_claim_portal',{p_org:org,p_user:user,p_request:request,p_params:params});},
    async savePortal(operation:any,url:string) {result(await admin.from('pc360_business_billing_portal_operations').update({result_url:url}).eq('id',operation.id).eq('org_id',operation.org_id));},
    stripe:{
      account:()=>stripe().accounts.retrieve(),
      product:(product:string)=>stripe().products.retrieve(product),
      createSession:(params:any,options:any)=>stripe().checkout.sessions.create(params,options),
      getSession:(session:string)=>stripe().checkout.sessions.retrieve(session),
      expireSession:(session:string,options:any)=>stripe().checkout.sessions.expire(session,{},options),
      createPortal:(params:any,options:any)=>stripe().billingPortal.sessions.create(params,options),
      portalConfiguration:(configuration:string)=>stripe().billingPortal.configurations.retrieve(configuration),
      getInvoice:(invoice:string)=>stripe().invoices.retrieve(invoice),
      getSubscription:(subscription:string)=>stripe().subscriptions.retrieve(subscription,{expand:['latest_invoice','items.data.price.product']}),
      verifyEvent:(body:string,signature:string,secret:string)=>stripe().webhooks.constructEventAsync(body,signature,secret,300,Stripe.createSubtleCryptoProvider()),
    },
  };
}
