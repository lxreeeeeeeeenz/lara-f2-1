#import <dlfcn.h>
// Persistent NSInvocation chain: the native main-run-loop timer executes the
// sequence without retaining Lara's RemoteCall session or executing app code.
static uint64_t gm_inv(IGDiagnosticBridge*b,uint64_t target,const char*signatureClass,const char*sel,NSArray<NSData*>*args){
    uint64_t selector=remote_sel(b.proc,sel);
    uint64_t sig=target?[b send:target selector:"methodSignatureForSelector:" a:selector b:0 c:0]:[b send:remote_getClass(b.proc,signatureClass) selector:"instanceMethodSignatureForSelector:" a:selector b:0 c:0];
    if(!sig || [b send:sig selector:"numberOfArguments" a:0 b:0 c:0]!=args.count+2)return 0;
    uint64_t inv=[b send:remote_getClass(b.proc,"NSInvocation") selector:"invocationWithMethodSignature:" a:sig b:0 c:0];
    [b send:inv selector:"setTarget:" a:target b:0 c:0];[b send:inv selector:"setSelector:" a:selector b:0 c:0];
    uint64_t buf=RemoteArbCall(b.proc,malloc,128);if(!buf)return 0;BOOL ok=YES;
    for(NSUInteger i=0;i<args.count;i++){
        NSString*t=ig_read_cstring(b.proc,[b send:sig selector:"getArgumentTypeAtIndex:" a:i+2 b:0 c:0],120);NSUInteger n=0;NSGetSizeAndAlignment(t.UTF8String,&n,NULL);
        if(n!=args[i].length || n>128 || ![b.proc remote_write:buf from:args[i].bytes size:n]){ok=NO;break;}[b send:inv selector:"setArgument:atIndex:" a:buf b:i+2 c:0];
    }
    RemoteArbCall(b.proc,free,buf);[b send:inv selector:"retainArguments" a:0 b:0 c:0];return ok?inv:0;
}
static BOOL gm_append(IGDiagnosticBridge*b,uint64_t seq,uint64_t inv,uint64_t out){
    if(!inv)return NO;[b send:seq selector:"addObject:" a:inv b:0 c:0];
    if(out){uint64_t capture=gm_inv(b,inv,NULL,"getReturnValue:",@[GR_ARG(out)]);if(!capture)return NO;[b send:seq selector:"addObject:" a:capture b:0 c:0];}return YES;
}
static BOOL gm_step(IGDiagnosticBridge*b,uint64_t seq,uint64_t target,const char*sel,NSArray*args,uint64_t out){return gm_append(b,seq,gm_inv(b,target,NULL,sel,args),out);}
static BOOL gm_feed(IGDiagnosticBridge*b,uint64_t seq,uint64_t inv,uint64_t slot,NSUInteger index){return gm_step(b,seq,inv,"setArgument:atIndex:",@[GR_ARG(slot),GR_ARG(index)],0);}
static BOOL gm_dynamic(IGDiagnosticBridge*b,uint64_t seq,uint64_t slot,const char*cls,const char*sel,NSArray*args,uint64_t out){
    uint64_t inv=gm_inv(b,0,cls,sel,args),nilTarget=0,setter=gm_inv(b,inv,NULL,"setTarget:",@[GR_ARG(nilTarget)]);
    return inv&&setter&&gm_feed(b,seq,setter,slot,2)&&gm_append(b,seq,setter,0)&&gm_append(b,seq,inv,out);
}
static void gm_stop(IGDiagnosticBridge*b,uint64_t motion){
    uint64_t timer=ig_diag_value(b,motion,"timer"),manager=ig_diag_value(b,motion,"manager");
    if(timer)[b readOnMain:timer selector:"invalidate" argument:0];if(manager)[b readOnMain:manager selector:"stopDeviceMotionUpdates" argument:0];
}
// Every scalar conversion uses NSInvocation's typed ABI, including boxing the
// acceleration components for a native NSPredicate (no expression evaluator).
static BOOL gm_box_axis(IGDiagnosticBridge*b,uint64_t seq,uint64_t data,uint64_t offset,uint64_t objectSlot,uint64_t dictionary,const char*key){
    double zero=0;uint64_t box=gm_inv(b,remote_getClass(b.proc,"NSNumber"),NULL,"numberWithDouble:",@[GR_ARG(zero)]);
    if(!box||!gm_feed(b,seq,box,data+offset,2)||!gm_append(b,seq,box,objectSlot))return NO;
    uint64_t nilObject=0,name=ig_string(b.proc,key),set=gm_inv(b,dictionary,NULL,"setObject:forKey:",@[GR_ARG(nilObject),GR_ARG(name)]);ig_release(b.proc,name);
    return set&&gm_feed(b,seq,set,objectSlot,2)&&gm_append(b,seq,set,0);
}
// Select one of two retained invocation sequences using a zero-extended BOOL.
static BOOL gt_choose(IGDiagnosticBridge*b,uint64_t seq,uint64_t indexSlot,uint64_t choices,uint64_t selectedSlot){
    NSUInteger zero=0;uint64_t select=gm_inv(b,choices,NULL,"objectAtIndex:",@[GR_ARG(zero)]),invoke=remote_sel(b.proc,"invoke");
    return select&&gm_feed(b,seq,select,indexSlot,2)&&gm_append(b,seq,select,selectedSlot)&&gm_dynamic(b,seq,selectedSlot,"NSArray","makeObjectsPerformSelector:",@[GR_ARG(invoke)],0);
}
static BOOL gt_store(IGDiagnosticBridge*b,uint64_t seq,uint64_t dict,const char*key,uint64_t slot){
    uint64_t name=ig_string(b.proc,key),nilObject=0,set=gm_inv(b,dict,NULL,"setObject:forKey:",@[GR_ARG(nilObject),GR_ARG(name)]);ig_release(b.proc,name);
    return set&&gm_feed(b,seq,set,slot,2)&&gm_append(b,seq,set,0);
}
static BOOL gt_number(IGDiagnosticBridge*b,uint64_t seq,uint64_t dict,const char*key,uint64_t slot,BOOL boolean,uint64_t objectSlot){
    double d=0;BOOL v=NO;uint64_t box=gm_inv(b,remote_getClass(b.proc,"NSNumber"),NULL,boolean?"numberWithBool:":"numberWithDouble:",boolean?@[GR_ARG(v)]:@[GR_ARG(d)]);
    return box&&gm_feed(b,seq,box,slot,2)&&gm_append(b,seq,box,objectSlot)&&gt_store(b,seq,dict,key,objectSlot);
}
static uint64_t gt_array(IGDiagnosticBridge*b){return ig_msg(b.proc,remote_getClass(b.proc,"NSMutableArray"),"array",0,0);}
static BOOL gt_value(IGDiagnosticBridge*b,uint64_t seq,uint64_t view,const char*key,uint64_t valuesSlot,uint64_t temp){
    uint64_t name=ig_string(b.proc,key),nilObject=0,set=gm_inv(b,view,NULL,"setValue:forKey:",@[GR_ARG(nilObject),GR_ARG(name)]);
    BOOL ok=gm_dynamic(b,seq,valuesSlot,"NSDictionary","objectForKey:",@[GR_ARG(name)],temp)&&gm_feed(b,seq,set,temp,2)&&gm_append(b,seq,set,0);ig_release(b.proc,name);return ok;
}
// Return in the original parent coordinate system. Preserve the currently
// displayed center/rotation on reparent, then animate to the saved geometry.
// A legacy UIKit animation context needs no injected completion block.
static BOOL gt_restore_entry(IGDiagnosticBridge*b,uint64_t seq,uint64_t entry,uint64_t view,uint64_t bytes,BOOL animated){
    RemoteCall*p=b.proc;uint64_t parentKey=ig_string(p,"parent"),valuesKey=ig_string(p,"values"),nilObject=0;
    CGPoint point=CGPointZero;double duration=0.45;NSInteger easeInOut=0;BOOL yes=YES;
    uint64_t ui=remote_getClass(p,"UIView"),convert=gm_inv(b,0,"UIView","convertPoint:toView:",@[GR_ARG(point),GR_ARG(nilObject)]),target=gm_inv(b,convert,NULL,"setTarget:",@[GR_ARG(nilObject)]),center=gm_inv(b,view,NULL,"setCenter:",@[GR_ARG(point)]);
    BOOL ok=convert&&target&&center&&gm_step(b,seq,entry,"objectForKey:",@[GR_ARG(parentKey)],bytes+56)&&gm_step(b,seq,view,"superview",@[],bytes+64)&&gm_step(b,seq,view,"center",@[],bytes+8);
    ok=ok&&gm_feed(b,seq,target,bytes+64,2)&&gm_append(b,seq,target,0)&&gm_feed(b,seq,convert,bytes+8,2)&&gm_feed(b,seq,convert,bytes+56,3)&&gm_append(b,seq,convert,bytes+8);
    ok=ok&&gm_dynamic(b,seq,bytes+56,"UIView","addSubview:",@[GR_ARG(view)],0)&&gm_feed(b,seq,center,bytes+8,2)&&gm_append(b,seq,center,0);
    if(animated)ok=ok&&gm_step(b,seq,ui,"beginAnimations:context:",@[GR_ARG(nilObject),GR_ARG(nilObject)],0)&&gm_step(b,seq,ui,"setAnimationDuration:",@[GR_ARG(duration)],0)&&gm_step(b,seq,ui,"setAnimationCurve:",@[GR_ARG(easeInOut)],0)&&gm_step(b,seq,ui,"setAnimationBeginsFromCurrentState:",@[GR_ARG(yes)],0);
    ok=ok&&gm_step(b,seq,entry,"objectForKey:",@[GR_ARG(valuesKey)],bytes+56);
    const char*keys[]={"transform","frame","alpha"};for(unsigned i=0;i<3&&ok;i++)ok=gt_value(b,seq,view,keys[i],bytes+56,bytes+112);
    if(animated)ok=ok&&gm_step(b,seq,ui,"commitAnimations",@[],0);
    ig_release(p,parentKey);ig_release(p,valuesKey);return ok;
}
static BOOL gt_build(IGDiagnosticBridge*b,uint64_t seq,uint64_t groups,uint64_t dict,uint64_t bytes){
    RemoteCall*p=b.proc;uint64_t falling=gt_array(b),restore=gt_array(b),transition=gt_array(b),empty=gt_array(b),choices=gt_array(b),eventChoices=gt_array(b);
    BOOL yes=YES,no=NO;CGAffineTransform identity=CGAffineTransformIdentity;
    uint64_t count=[b send:groups selector:"count" a:0 b:0 c:0];BOOL ok=YES;
    for(uint64_t i=0;i<count&&ok;i++){
        uint64_t g=[b send:groups selector:"objectAtIndex:" a:i b:0 c:0],overlay=ig_diag_value(b,g,"overlay"),animator=ig_diag_value(b,g,"animator"),entries=ig_diag_value(b,g,"entries");
        ok=gm_step(b,falling,overlay,"setHidden:",@[GR_ARG(no)],0)&&gm_step(b,restore,animator,"removeAllBehaviors",@[],0);
        uint64_t n=[b send:entries selector:"count" a:0 b:0 c:0];if(n>256)return NO;
        for(uint64_t j=0;j<n&&ok;j++){
            uint64_t entry=[b send:entries selector:"objectAtIndex:" a:j b:0 c:0],view=ig_diag_value(b,entry,"view");const char*names[]={"transform","frame","alpha"};uint64_t keys=ig_diag_keys(b,names,3);
            // Capture fresh geometry and parent on each activation, not on arming.
            ok=gm_step(b,falling,view,"dictionaryWithValuesForKeys:",@[GR_ARG(keys)],bytes+112)&&gt_store(b,falling,entry,"values",bytes+112);
            ok=ok&&gm_step(b,falling,view,"superview",@[],bytes+112)&&gt_store(b,falling,entry,"parent",bytes+112);
            CGRect zero=CGRectZero;uint64_t convert=gm_inv(b,view,NULL,"convertRect:toView:",@[GR_ARG(zero),GR_ARG(overlay)]),frame=gm_inv(b,view,NULL,"setFrame:",@[GR_ARG(zero)]);
            ok=ok&&gm_step(b,falling,view,"bounds",@[],bytes+8)&&gm_feed(b,falling,convert,bytes+8,2)&&gm_append(b,falling,convert,bytes+8);
            ok=ok&&gm_step(b,falling,overlay,"addSubview:",@[GR_ARG(view)],0)&&gm_step(b,falling,view,"setTransform:",@[GR_ARG(identity)],0)&&gm_feed(b,falling,frame,bytes+8,2)&&gm_append(b,falling,frame,0);
            ok=ok&&gt_restore_entry(b,restore,entry,view,bytes,YES);
        }
        const char*behaviors[]={"collision","physics","gravity"};for(unsigned k=0;k<3&&ok;k++){uint64_t behavior=ig_diag_value(b,g,behaviors[k]);if(!behavior)return NO;ok=gm_step(b,falling,animator,"addBehavior:",@[GR_ARG(behavior)],0);}
        ok=ok&&gm_step(b,restore,overlay,"setHidden:",@[GR_ARG(yes)],0);
    }
    uint64_t key=ig_string(p,"falling"),one=ig_number(p,1),zeroNumber=ig_number(p,0);
    ok=ok&&gm_step(b,falling,dict,"setObject:forKey:",@[GR_ARG(one),GR_ARG(key)],0)&&gm_step(b,restore,dict,"setObject:forKey:",@[GR_ARG(zeroNumber),GR_ARG(key)],0);
    [b send:choices selector:"addObject:" a:falling b:0 c:0];[b send:choices selector:"addObject:" a:restore b:0 c:0];
    ok=ok&&gm_step(b,transition,dict,"objectForKey:",@[GR_ARG(key)],bytes+112)&&gm_dynamic(b,transition,bytes+112,"NSNumber","boolValue",@[],bytes+96)&&gt_choose(b,transition,bytes+96,choices,bytes+88);ig_release(p,key);
    key=ig_string(p,"sampleTime");ok=ok&&gm_step(b,transition,dict,"objectForKey:",@[GR_ARG(key)],bytes+112)&&gt_store(b,transition,dict,"lastToggleTime",bytes+112);ig_release(p,key);
    [b send:eventChoices selector:"addObject:" a:empty b:0 c:0];[b send:eventChoices selector:"addObject:" a:transition b:0 c:0];
    ig_put(p,dict,"falling",zeroNumber);ig_put(p,dict,"latch",zeroNumber);ig_put(p,dict,"lastToggleTime",zeroNumber);
    uint64_t clock=ig_msg(p,remote_getClass(p,"NSProcessInfo"),"processInfo",0,0);
    ok=ok&&gm_step(b,seq,clock,"systemUptime",@[],bytes+104)&&gt_number(b,seq,dict,"sampleTime",bytes+104,NO,bytes+112);
    uint64_t format=ig_string(p,"x*x + y*y + z*z > 0.64 AND latch == 0 AND sampleTime - lastToggleTime >= 0.9"),predicate=ig_msg(p,remote_getClass(p,"NSPredicate"),"predicateWithFormat:",format,0);ig_release(p,format);
    ok=ok&&predicate&&gm_step(b,seq,predicate,"evaluateWithObject:",@[GR_ARG(dict)],bytes+80)&&gt_choose(b,seq,bytes+80,eventChoices,bytes+88);
    // Hysteresis: re-arm below 0.35g, rather than at the activation threshold.
    format=ig_string(p,"x*x + y*y + z*z > 0.1225 AND (latch == 1 OR x*x + y*y + z*z > 0.64)");predicate=ig_msg(p,remote_getClass(p,"NSPredicate"),"predicateWithFormat:",format,0);ig_release(p,format);
    ok=ok&&predicate&&gm_step(b,seq,predicate,"evaluateWithObject:",@[GR_ARG(dict)],bytes+72)&&gt_number(b,seq,dict,"latch",bytes+72,YES,bytes+112);
    return ok;
}

static BOOL gm_install(IGDiagnosticBridge*b,uint64_t groups,NSMutableString*report,BOOL toggle){
    RemoteCall*p=b.proc;uint64_t count=[b send:groups selector:"count" a:0 b:0 c:0];if(!count||count>32)return NO;
    uint64_t first=[b send:groups selector:"objectAtIndex:" a:0 b:0 c:0],previous=ig_diag_value(b,first,"motion");if(previous)gm_stop(b,previous);
    if(!remote_getClass(p,"CMMotionManager")){uint64_t path=ig_string(p,"/System/Library/Frameworks/CoreMotion.framework/CoreMotion"),cpath=[b send:path selector:"UTF8String" a:0 b:0 c:0];RemoteArbCall(p,dlopen,cpath,RTLD_NOW);ig_release(p,path);}
    uint64_t manager=gr_new(b,"CMMotionManager","init",@[]);if(!manager)return NO;
    uint64_t motion=ig_msg(p,remote_getClass(p,"NSMutableDictionary"),"dictionary",0,0);ig_put(p,motion,"manager",manager);ig_put(p,first,"motion",motion);
    BOOL available=NO;if(!gr_call(b,manager,"isDeviceMotionAvailable",@[],&available,sizeof(available))||!available){[report appendString:@"CoreMotion is unavailable in SpringBoard."];return NO;}
    gr_values(b,manager,@{@"deviceMotionUpdateInterval":@0.1});[b readOnMain:manager selector:"startDeviceMotionUpdates" argument:0];
    uint64_t sample=0;for(unsigned i=0;i<20&&!sample&&!b.failed;i++){sample=[b readOnMain:manager selector:"deviceMotion" argument:0];if(!sample)usleep(100000);}
    if(!sample){[report appendString:@"CoreMotion started but supplied no sample; fixed gravity remains available."];gm_stop(b,motion);return NO;}
    uint64_t bytes=RemoteArbCall(p,malloc,128);if(!bytes){gm_stop(b,motion);return NO;}uint8_t zeros[128]={0};[p remote_write:bytes from:zeros size:128];
    NSUInteger length=128;BOOL freeWhenDone=YES;uint64_t buffer=0;
    BOOL owned=gr_call(b,remote_getClass(p,"NSData"),"dataWithBytesNoCopy:length:freeWhenDone:",@[GR_ARG(bytes),GR_ARG(length),GR_ARG(freeWhenDone)],&buffer,8);
    if(!owned||!buffer){RemoteArbCall(p,free,bytes);gm_stop(b,motion);return NO;}ig_put(p,motion,"buffer",buffer);
    uint64_t seq=ig_msg(p,remote_getClass(p,"NSMutableArray"),"array",0,0);ig_put(p,motion,"sequence",seq);
    // scratch layout: motion object(0), gravity xyz(8), acceleration xyz(32),
    // boxed axis(56), inverse Y object(64), predicate BOOL(72).
    BOOL ok=gm_step(b,seq,manager,"deviceMotion",@[],bytes);
    ok=ok&&gm_dynamic(b,seq,bytes,"CMDeviceMotion","gravity",@[],bytes+8);
    ok=ok&&gm_dynamic(b,seq,bytes,"CMDeviceMotion","userAcceleration",@[],bytes+32);
    uint64_t dict=ig_msg(p,remote_getClass(p,"NSMutableDictionary"),"dictionary",0,0);ig_put(p,motion,"samples",dict);
    const char*axes[]={"x","y","z"};for(unsigned i=0;i<3;i++)ok=ok&&gm_box_axis(b,seq,bytes+32,i*8,bytes+56,dict,axes[i]);
    // Invert CoreMotion Y (up) for UIKit Y (down) through native decimal math.
    uint64_t minusString=ig_string(p,"-1"),minus=ig_msg(p,remote_getClass(p,"NSDecimalNumber"),"decimalNumberWithString:",minusString,0);ig_release(p,minusString);
    for(unsigned axis=0;axis<2;axis++){
        uint64_t slot=axis?bytes+40:bytes+16;double zero=0;
        uint64_t box=gm_inv(b,remote_getClass(p,"NSNumber"),NULL,"numberWithDouble:",@[GR_ARG(zero)]);
        ok=ok&&gm_feed(b,seq,box,slot,2)&&gm_append(b,seq,box,bytes+56);
        ok=ok&&gm_dynamic(b,seq,bytes+56,"NSNumber","stringValue",@[],bytes+56);
        uint64_t nilObject=0,decimal=gm_inv(b,remote_getClass(p,"NSDecimalNumber"),NULL,"decimalNumberWithString:",@[GR_ARG(nilObject)]);
        ok=ok&&gm_feed(b,seq,decimal,bytes+56,2)&&gm_append(b,seq,decimal,bytes+56);
        ok=ok&&gm_dynamic(b,seq,bytes+56,"NSDecimalNumber","decimalNumberByMultiplyingBy:",@[GR_ARG(minus)],bytes+64);
        ok=ok&&gm_dynamic(b,seq,bytes+64,"NSNumber","doubleValue",@[],slot);
    }
    uint64_t format=ig_string(p,"x*x + y*y + z*z > 0.64"),predicate=ig_msg(p,remote_getClass(p,"NSPredicate"),"predicateWithFormat:",format,0);ig_release(p,format);
    if(!predicate)ok=NO;
    ok=ok&&gm_step(b,seq,predicate,"evaluateWithObject:",@[GR_ARG(dict)],bytes+72);
    for(uint64_t i=0;i<count&&ok;i++){
        uint64_t group=[b send:groups selector:"objectAtIndex:" a:i b:0 c:0],gravity=ig_diag_value(b,group,"gravity"),items=ig_diag_value(b,group,"items"),animator=ig_diag_value(b,group,"animator");
        if(!gravity||!items||!animator){ok=NO;break;}
        CGVector v={0,1};uint64_t direction=gm_inv(b,gravity,NULL,"setGravityDirection:",@[GR_ARG(v)]);ok=gm_feed(b,seq,direction,bytes+8,2)&&gm_append(b,seq,direction,0);
        if(toggle)continue;
        NSInteger instantaneous=1;uint64_t oldPush=ig_diag_value(b,group,"motionPush");if(oldPush)[b readOnMain:animator selector:"removeBehavior:" argument:oldPush];
        uint64_t push=gr_new(b,"UIPushBehavior","initWithItems:mode:",@[GR_ARG(items),GR_ARG(instantaneous)]);if(!push){ok=NO;break;}
        ig_put(p,group,"motionPush",push);[b readOnMain:animator selector:"addBehavior:" argument:push];
        uint64_t pushDirection=gm_inv(b,push,NULL,"setPushDirection:",@[GR_ARG(v)]);BOOL active=NO;uint64_t activate=gm_inv(b,push,NULL,"setActive:",@[GR_ARG(active)]);
        ok=ok&&gm_feed(b,seq,pushDirection,bytes+32,2)&&gm_append(b,seq,pushDirection,0)&&gm_feed(b,seq,activate,bytes+72,2)&&gm_append(b,seq,activate,0);
    }
    if(toggle)ok=ok&&gt_build(b,seq,groups,dict,bytes);
    uint64_t remoteInvoke=remote_sel(p,"invoke"),driver=gm_inv(b,seq,NULL,"makeObjectsPerformSelector:",@[GR_ARG(remoteInvoke)]);
    double interval=0.1;uint64_t timerSelector=remote_sel(p,"invoke"),nilObject=0,timer=0;BOOL repeats=YES;
    ok=ok&&driver&&gr_call(b,remote_getClass(p,"NSTimer"),"scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:",@[GR_ARG(interval),GR_ARG(driver),GR_ARG(timerSelector),GR_ARG(nilObject),GR_ARG(repeats)],&timer,8);
    if(timer){
        ig_put(p,motion,"timer",timer);uint64_t loop=[b readOnMain:remote_getClass(p,"NSRunLoop") selector:"mainRunLoop" argument:0],mode=ig_string(p,NSRunLoopCommonModes.UTF8String);
        ok=ok&&ig_main_two_objects(b,loop,"addTimer:forMode:",timer,mode);ig_release(p,mode);
    }
    if(!ok||b.failed){gm_stop(b,motion);return NO;}
    if(toggle){[report appendString:@"Shake Toggle armed: first shake drops icons; next shake smoothly restores them in 0.45s. Cooldown 0.9s with hysteresis. Restore Icons disables the mode. "];return YES;}
    [report appendFormat:@"Motion enabled for %llu groups: 10 Hz native CoreMotion, tilt gravity, shake impulses above 0.8 g. Restore Icons stops sensors and timer. ",count];return YES;
}
static NSString *gr_motion_mode(RemoteCall*proc,BOOL toggle){
    if(!proc)return @"Motion: RemoteCall is not ready.";IGDiagnosticBridge*b=[IGDiagnosticBridge new];b.proc=proc;b.selectors=[NSMutableDictionary dictionary];
    uint64_t pool=ig_msg(proc,ig_msg(proc,remote_getClass(proc,"NSAutoreleasePool"),"alloc",0,0),"init",0,0);b.operations=ig_msg(proc,ig_msg(proc,remote_getClass(proc,"NSMutableArray"),"alloc",0,0),"init",0,0);
    @try{uint64_t app=[b readOnMain:remote_getClass(proc,"UIApplication") selector:"sharedApplication" argument:0],groups=RemoteArbCall(proc,objc_getAssociatedObject,app,remote_sel(proc,"lara.gravity.groups.v1"));if(!groups)return @"Enable Gravity first, then enable Tilt & Shake.";uint64_t first=[b send:groups selector:"objectAtIndex:" a:0 b:0 c:0],armed=ig_diag_value(b,first,"armed");if(!toggle && [b send:armed selector:"boolValue" a:0 b:0 c:0])return @"Shake Toggle is armed. Use Enable Gravity first to switch to immediate Tilt & Shake.";NSMutableString*report=[NSMutableString string];BOOL ok=gm_install(b,groups,report,toggle);return [NSString stringWithFormat:@"Motion %@: %@ %@",ok?@"ready":@"failed",report,b.failureReason?:@""];}
    @finally{ig_msg(proc,pool,"drain",0,0);if(b.operations)[b send:b.operations selector:"performSelectorOnMainThread:withObject:waitUntilDone:" a:remote_sel(proc,"release") b:0 c:1];}
}

NSString *lara_live_gravity_motion(RemoteCall*proc){return gr_motion_mode(proc,NO);}
