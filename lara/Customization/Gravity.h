// UIKit Dynamics adaptation inspired by Cyanide Gravity Lite / Julio Verne.
// Uses Lara's existing RemoteCall; no changes to its transport or exploit.
static BOOL gr_call(IGDiagnosticBridge *b,uint64_t obj,const char *sel,NSArray<NSData*> *args,void *ret,NSUInteger size) {
    uint64_t sig=[b send:obj selector:"methodSignatureForSelector:" a:remote_sel(b.proc,sel) b:0 c:0];
    if(!sig || [b send:sig selector:"numberOfArguments" a:0 b:0 c:0]!=args.count+2)return NO;
    uint64_t inv=[b send:remote_getClass(b.proc,"NSInvocation") selector:"invocationWithMethodSignature:" a:sig b:0 c:0];
    [b send:inv selector:"setTarget:" a:obj b:0 c:0];[b send:inv selector:"setSelector:" a:remote_sel(b.proc,sel) b:0 c:0];
    uint64_t scratch=RemoteArbCall(b.proc,malloc,128);if(!scratch)return NO;
    BOOL ok=YES;
    @try {
        for(NSUInteger i=0;i<args.count;i++) {
            uint64_t enc=[b send:sig selector:"getArgumentTypeAtIndex:" a:i+2 b:0 c:0];NSString *type=ig_read_cstring(b.proc,enc,120);NSUInteger n=0;
            NSGetSizeAndAlignment(type.UTF8String,&n,NULL);
            if(n!=args[i].length || n>128 || ![b.proc remote_write:scratch from:args[i].bytes size:n]){ok=NO;break;}
            [b send:inv selector:"setArgument:atIndex:" a:scratch b:i+2 c:0];
        }
        if(ok){[b send:inv selector:"retainArguments" a:0 b:0 c:0];ok=[b readOnMain:inv selector:"invoke" argument:0] && !b.failed;}
        if(ok && size){NSUInteger n=[b send:sig selector:"methodReturnLength" a:0 b:0 c:0];ok=n==size && n<=128;if(ok){[b send:inv selector:"getReturnValue:" a:scratch b:0 c:0];ok=[b.proc remoteRead:scratch to:ret size:size];}}
    } @finally {RemoteArbCall(b.proc,free,scratch);}
    return ok;
}
#define GR_ARG(x) [NSData dataWithBytes:&(x) length:sizeof(x)]
static uint64_t gr_new(IGDiagnosticBridge*b,const char *cls,const char *init,NSArray *args){
    uint64_t obj=ig_msg(b.proc,remote_getClass(b.proc,cls),"alloc",0,0),result=0;
    if(!obj || !gr_call(b,obj,init,args,&result,8))return 0;
    [b readOnMain:result selector:"autorelease" argument:0];return result;
}
static BOOL gr_values(IGDiagnosticBridge*b,uint64_t obj,NSDictionary *values){
    uint64_t d=ig_msg(b.proc,remote_getClass(b.proc,"NSMutableDictionary"),"dictionary",0,0);
    for(NSString*k in values)ig_put(b.proc,d,k.UTF8String,ig_number(b.proc,[values[k] doubleValue]));
    return [b readOnMain:obj selector:"setValuesForKeysWithDictionary:" argument:d] && !b.failed;
}
#include "GravityMotion.h"

static BOOL gr_restore(IGDiagnosticBridge*b,uint64_t groups,BOOL animated){
    uint64_t count=[b send:groups selector:"count" a:0 b:0 c:0];if(count>32)return NO;
    uint64_t bytes=RemoteArbCall(b.proc,malloc,128);if(!bytes)return NO;uint8_t zero[128]={0};[b.proc remote_write:bytes from:zero size:128];
    BOOL ok=YES;uint64_t seq=gt_array(b);
    @try{
        for(uint64_t i=0;i<count&&ok;i++){
            uint64_t group=[b send:groups selector:"objectAtIndex:" a:i b:0 c:0],motion=ig_diag_value(b,group,"motion");if(motion)gm_stop(b,motion);
            uint64_t animator=ig_diag_value(b,group,"animator"),entries=ig_diag_value(b,group,"entries"),overlay=ig_diag_value(b,group,"overlay");
            if(animator)ok=gm_step(b,seq,animator,"removeAllBehaviors",@[],0);
            uint64_t n=[b send:entries selector:"count" a:0 b:0 c:0];if(n>256)return NO;
            for(uint64_t j=0;j<n&&ok;j++){
                uint64_t entry=[b send:entries selector:"objectAtIndex:" a:j b:0 c:0],view=ig_diag_value(b,entry,"view");
                ok=view&&ig_diag_value(b,entry,"parent")&&ig_diag_value(b,entry,"values")&&gt_restore_entry(b,seq,entry,view,bytes,animated);
            }
            if(overlay)ok=ok&&gm_step(b,seq,overlay,"removeFromSuperview",@[],0);
        }
        uint64_t invoke=remote_sel(b.proc,"invoke"),driver=ok?gm_inv(b,seq,NULL,"makeObjectsPerformSelector:",@[GR_ARG(invoke)]):0;
        return driver&&[b readOnMain:driver selector:"invoke" argument:0]&&!b.failed;
    }@finally{RemoteArbCall(b.proc,free,bytes);}
}

static NSString *gr_prepare(RemoteCall *proc,bool enabled,double strength,double bounce,BOOL armed){
    if(!proc)return @"Gravity: RemoteCall is not ready.";
    IGDiagnosticBridge*b=[IGDiagnosticBridge new];b.proc=proc;b.selectors=[NSMutableDictionary dictionary];
    uint64_t pool=ig_msg(proc,ig_msg(proc,remote_getClass(proc,"NSAutoreleasePool"),"alloc",0,0),"init",0,0);
    b.operations=ig_msg(proc,ig_msg(proc,remote_getClass(proc,"NSMutableArray"),"alloc",0,0),"init",0,0);
    @try{
        uint64_t app=[b readOnMain:remote_getClass(proc,"UIApplication") selector:"sharedApplication" argument:0];
        uint64_t key=remote_sel(proc,"lara.gravity.groups.v1"),old=RemoteArbCall(proc,objc_getAssociatedObject,app,key);
        if(old && !gr_restore(b,old,!enabled))return @"Gravity: restore failed; state retained. Try Restore again.";
        RemoteArbCall(proc,objc_setAssociatedObject,app,key,0,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if(!enabled)return @"Gravity: original icon parents and geometry restored.";
        uint64_t groups=ig_msg(proc,remote_getClass(proc,"NSMutableArray"),"array",0,0);
        RemoteArbCall(proc,objc_setAssociatedObject,app,key,groups,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        uint64_t windows=[b readOnMain:app selector:"windows" argument:0],queue[2048];unsigned head=0,tail=0,total=0;
        uint64_t n=[b send:windows selector:"count" a:0 b:0 c:0];if(n>64)return @"Gravity: unexpected window count.";
        for(uint64_t i=0;i<n;i++)queue[tail++]=[b send:windows selector:"objectAtIndex:" a:i b:0 c:0];
        uint64_t listClass=remote_getClass(proc,"SBIconListView"),iconClass=remote_getClass(proc,"SBIconView");BOOL ok=listClass&&iconClass;NSDate*deadline=[NSDate dateWithTimeIntervalSinceNow:40];
        while(head<tail && ok && !b.failed && deadline.timeIntervalSinceNow>0){
            uint64_t view=queue[head++];BOOL list=[b send:view selector:"isKindOfClass:" a:listClass b:0 c:0];
            uint64_t children=[b readOnMain:view selector:"subviews" argument:0];n=[b send:children selector:"count" a:0 b:0 c:0];if(n>256||tail+n>2048){ok=NO;break;}
            if(!list){for(uint64_t i=0;i<n;i++)queue[tail++]=[b send:children selector:"objectAtIndex:" a:i b:0 c:0];continue;}
            CGRect bounds=CGRectZero;if(!gr_call(b,view,"bounds",@[],&bounds,sizeof(bounds))||bounds.size.width<50||bounds.size.height<50)continue;
            uint64_t items=ig_msg(proc,remote_getClass(proc,"NSMutableArray"),"array",0,0),entries=ig_msg(proc,remote_getClass(proc,"NSMutableArray"),"array",0,0);
            // Prefer the native icon collection; do not traverse widget internals.
            for(NSString *selector in @[@"visibleIconViews",@"iconViews"]) {
                if(![b send:view selector:"respondsToSelector:" a:remote_sel(proc,selector.UTF8String) b:0 c:0])continue;
                uint64_t candidates=[b readOnMain:view selector:selector.UTF8String argument:0];
                if(candidates && ![b send:candidates selector:"respondsToSelector:" a:remote_sel(proc,"objectAtIndex:") b:0 c:0] && [b send:candidates selector:"respondsToSelector:" a:remote_sel(proc,"allObjects") b:0 c:0])candidates=[b readOnMain:candidates selector:"allObjects" argument:0];
                uint64_t count=[b send:candidates selector:"count" a:0 b:0 c:0];
                if(count && count<=128 && [b send:candidates selector:"respondsToSelector:" a:remote_sel(proc,"objectAtIndex:") b:0 c:0]){children=candidates;n=count;break;}
            }
            for(uint64_t i=0;i<n;i++){
                uint64_t icon=[b send:children selector:"objectAtIndex:" a:i b:0 c:0];if(![b send:icon selector:"isKindOfClass:" a:iconClass b:0 c:0] || [ig_classname(proc,icon) containsString:@"Widget"])continue;
                const char*fields[]={"frame","transform","alpha"};uint64_t ks=ig_diag_keys(b,fields,3),values=[b readOnMain:icon selector:"dictionaryWithValuesForKeys:" argument:ks];
                uint64_t entry=ig_msg(proc,remote_getClass(proc,"NSMutableDictionary"),"dictionary",0,0);ig_put(proc,entry,"view",icon);ig_put(proc,entry,"parent",[b readOnMain:icon selector:"superview" argument:0]);ig_put(proc,entry,"values",values);
                [b send:entries selector:"addObject:" a:entry b:0 c:0];[b send:items selector:"addObject:" a:icon b:0 c:0];
            }
            uint64_t count=[b send:items selector:"count" a:0 b:0 c:0];if(!count)continue;
            if([b send:groups selector:"count" a:0 b:0 c:0]>=32){ok=NO;break;}
            uint64_t group=ig_msg(proc,remote_getClass(proc,"NSMutableDictionary"),"dictionary",0,0);ig_put(proc,group,"entries",entries);ig_put(proc,group,"armed",ig_number(proc,armed?1:0));[b send:groups selector:"addObject:" a:group b:0 c:0];
            CGRect frame=bounds;uint64_t overlay=gr_new(b,"UIView","initWithFrame:",@[GR_ARG(frame)]);if(!overlay){ok=NO;break;}ig_put(proc,group,"overlay",overlay);
            [b readOnMain:view selector:"addSubview:" argument:overlay];
            if(armed)gr_values(b,overlay,@{@"hidden":@YES});
            for(uint64_t i=0;i<count&&!armed;i++){
                uint64_t icon=[b send:items selector:"objectAtIndex:" a:i b:0 c:0];CGRect r=CGRectZero,converted=CGRectZero;
                if(!gr_call(b,icon,"bounds",@[],&r,sizeof(r)) || !gr_call(b,icon,"convertRect:toView:",@[GR_ARG(r),GR_ARG(overlay)],&converted,sizeof(converted))){ok=NO;break;}
                [b readOnMain:overlay selector:"addSubview:" argument:icon];CGAffineTransform identity=CGAffineTransformIdentity;
                if(!gr_call(b,icon,"setTransform:",@[GR_ARG(identity)],NULL,0)||!gr_call(b,icon,"setFrame:",@[GR_ARG(converted)],NULL,0)){ok=NO;break;}
            }
            if(!ok)break;
            uint64_t animator=gr_new(b,"UIDynamicAnimator","initWithReferenceView:",@[GR_ARG(overlay)]);ig_put(proc,group,"animator",animator);
            ig_put(proc,group,"items",items);
            uint64_t gravity=gr_new(b,"UIGravityBehavior","initWithItems:",@[GR_ARG(items)]),collision=gr_new(b,"UICollisionBehavior","initWithItems:",@[GR_ARG(items)]),physics=gr_new(b,"UIDynamicItemBehavior","initWithItems:",@[GR_ARG(items)]);
            ig_put(proc,group,"gravity",gravity);ig_put(proc,group,"collision",collision);ig_put(proc,group,"physics",physics);
            ok=animator&&gravity&&collision&&physics;
            ok=ok&&gr_values(b,gravity,@{@"magnitude":@(fmax(0.1,fmin(5,strength)))});
            ok=ok&&gr_values(b,collision,@{@"translatesReferenceBoundsIntoBoundary":@YES});
            ok=ok&&gr_values(b,physics,@{@"elasticity":@(fmax(0,fmin(1,bounce))),@"friction":@0.2,@"allowsRotation":@YES});
            if(ok&&!armed){[b readOnMain:animator selector:"addBehavior:" argument:collision];[b readOnMain:animator selector:"addBehavior:" argument:physics];[b readOnMain:animator selector:"addBehavior:" argument:gravity];total+=(unsigned)count;}
            if(ok&&armed)total+=(unsigned)count;
        }
        if(!ok||b.failed||head<tail||!total){NSString*reason=b.failureReason?:(!total?@"No SBIconView items found":@"Incomplete traversal");b.failed=NO;BOOL restored=gr_restore(b,groups,NO);if(restored)RemoteArbCall(proc,objc_setAssociatedObject,app,key,0,OBJC_ASSOCIATION_RETAIN_NONATOMIC);return [NSString stringWithFormat:@"Gravity failed: %@. Restored=%d",reason,restored];}
        if(armed)return @"Gravity prepared: icons remain in place.";
        return [NSString stringWithFormat:@"Gravity enabled for %u icons. Return to Home Screen. Use Restore Icons to stop. ",total];
    } @finally {ig_msg(proc,pool,"drain",0,0);if(b.operations)[b send:b.operations selector:"performSelectorOnMainThread:withObject:waitUntilDone:" a:remote_sel(proc,"release") b:0 c:1];}
}

NSString *lara_live_gravity(RemoteCall *proc,bool enabled,double strength,double bounce){return gr_prepare(proc,enabled,strength,bounce,NO);}
NSString *lara_live_gravity_toggle(RemoteCall*proc){
    NSString *prepared=gr_prepare(proc,YES,1.0,0.35,YES);
    if(![prepared hasPrefix:@"Gravity prepared:"])return prepared;
    NSString *result=gr_motion_mode(proc,YES);
    if(![result hasPrefix:@"Motion ready:"]){NSString *restore=lara_live_gravity(proc,NO,1.0,0.35);return [result stringByAppendingFormat:@"\n%@",restore];}
    return result;
}
