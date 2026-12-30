// Recolor the rendered glyphs after native STUI drawing, rather than relying
// on style properties that may be reset when returning to the Home Screen.
typedef struct CAColorMatrix {
    float m11,m12,m13,m14,m15,m21,m22,m23,m24,m25;
    float m31,m32,m33,m34,m35,m41,m42,m43,m44,m45;
} SB9Matrix;
static SB9Matrix sb9_matrix(NSArray<NSNumber*>*rgb){
    SB9Matrix m={0};m.m15=rgb[0].floatValue;m.m25=rgb[1].floatValue;m.m35=rgb[2].floatValue;m.m44=1;return m;
}
static uint64_t sb9_key(RemoteCall*p){return remote_sel(p,"lara.statusColors.layerSession.v9");}
static uint64_t sb9_kept(IGDiagnosticBridge*b,uint64_t layer){
    uint64_t all=[b readOnMain:layer selector:"filters" argument:0],n=[b send:all selector:"count" a:0 b:0 c:0];if(n>64)return 0;
    uint64_t kept=ig_msg(b.proc,remote_getClass(b.proc,"NSMutableArray"),"array",0,0);
    for(uint64_t i=0;i<n;i++){uint64_t f=[b send:all selector:"objectAtIndex:" a:i b:0 c:0];if(!sb_is_owned_filter(b,f))[b send:kept selector:"addObject:" a:f b:0 c:0];}
    return kept;
}
static BOOL sb9_stop(IGDiagnosticBridge*b,uint64_t app){
    uint64_t state=RemoteArbCall(b.proc,objc_getAssociatedObject,app,sb9_key(b.proc));if(!state)return YES;
    uint64_t timer=ig_diag_value(b,state,"timer");if(timer)[b readOnMain:timer selector:"invalidate" argument:0];
    uint64_t seen=ig_diag_value(b,state,"seen"),entries=seen?[b readOnMain:seen selector:"allObjects" argument:0]:ig_diag_value(b,state,"entries"),n=[b send:entries selector:"count" a:0 b:0 c:0];if(n>4096)return NO;
    for(uint64_t i=0;i<n&&!b.failed;i++){
        uint64_t entry=[b send:entries selector:"objectAtIndex:" a:i b:0 c:0],layer=seen?entry:ig_diag_value(b,entry,"layer"),kept=sb9_kept(b,layer);
        if(!kept)return NO;[b readOnMain:layer selector:"setFilters:" argument:kept];
    }
    if(b.failed)return NO;RemoteArbCall(b.proc,objc_setAssociatedObject,app,sb9_key(b.proc),0,OBJC_ASSOCIATION_RETAIN_NONATOMIC);return YES;
}
static uint64_t sb9_filter(IGDiagnosticBridge*b,NSString*kind,NSArray*rgb,uint64_t*matrixOut){
    SB9Matrix matrix=sb9_matrix(rgb);uint64_t scratch=RemoteArbCall(b.proc,malloc,sizeof(matrix));if(!scratch)return 0;
    uint64_t encoding=ig_string(b.proc,@encode(SB9Matrix)),type=[b send:encoding selector:"UTF8String" a:0 b:0 c:0],value=0;
    BOOL ready=[b.proc remote_write:scratch from:&matrix size:sizeof(matrix)]&&gr_call(b,remote_getClass(b.proc,"NSValue"),"valueWithBytes:objCType:",@[GR_ARG(scratch),GR_ARG(type)],&value,8);
    ig_release(b.proc,encoding);RemoteArbCall(b.proc,free,scratch);if(!ready||!value)return 0;
    uint64_t typeName=ig_string(b.proc,"colorMatrix"),filter=[b readOnMain:remote_getClass(b.proc,"CAFilter") selector:"filterWithType:" argument:typeName];ig_release(b.proc,typeName);if(!filter)return 0;
    uint64_t config=ig_msg(b.proc,remote_getClass(b.proc,"NSMutableDictionary"),"dictionary",0,0),name=ig_string(b.proc,[[NSString stringWithFormat:@"lara.statusColors.render.v9.%@",kind] UTF8String]);
    ig_put(b.proc,config,"name",name);ig_put(b.proc,config,"inputColorMatrix",value);ig_release(b.proc,name);
    if(![b readOnMain:filter selector:"setValuesForKeysWithDictionary:" argument:config])return 0;
    uint64_t key=ig_string(b.proc,"inputColorMatrix"),read=[b readOnMain:filter selector:"valueForKey:" argument:key];ig_release(b.proc,key);
    if(!read||!RemoteArbCall(b.proc,CFEqual,read,value))return 0;*matrixOut=value;return filter;
}
#include "StatusBarLive.h"

NSString *status_bar_apply_colors(RemoteCall*proc,bool enabled,NSString*paletteJSON){
    if(!proc)return @"Status bar: RemoteCall is not ready.";
    if(paletteJSON.length>1024)return @"Status bar: invalid palette.";
    id config=paletteJSON?[NSJSONSerialization JSONObjectWithData:[paletteJSON dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil]:nil;
    if(![config isKindOfClass:NSDictionary.class])return @"Status bar: invalid palette.";
    NSArray*kinds=@[@"wifi",@"cellular",@"network",@"battery"];NSMutableDictionary*colors=[NSMutableDictionary dictionary];
    for(NSString*kind in kinds){NSArray*rgb=sb_parse_hex(config[kind]);if(!rgb)return @"Status bar: invalid color.";colors[kind]=rgb;}
    IGDiagnosticBridge*b=[IGDiagnosticBridge new];b.proc=proc;b.selectors=[NSMutableDictionary dictionary];
    uint64_t pool=ig_msg(proc,ig_msg(proc,remote_getClass(proc,"NSAutoreleasePool"),"alloc",0,0),"init",0,0);b.operations=ig_msg(proc,ig_msg(proc,remote_getClass(proc,"NSMutableArray"),"alloc",0,0),"init",0,0);
    BOOL installing=NO;
    @try{
        uint64_t app=[b readOnMain:remote_getClass(proc,"UIApplication") selector:"sharedApplication" argument:0];if(!app||b.failed)return @"Status bar: no main-thread app.";
        if(!sb9_stop(b,app))return @"Status bar: could not restore the previous session.";
        if(!enabled)return @"System status-bar colors restored.";
        uint64_t state=ig_msg(proc,remote_getClass(proc,"NSMutableDictionary"),"dictionary",0,0),seq=gt_array(b);ig_put(proc,state,"sequence",seq);
        RemoteArbCall(proc,objc_setAssociatedObject,app,sb9_key(proc),state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);installing=YES;
        if(!sl_build(b,seq,app,state,colors))return @"Status bar: live discovery sequence failed.";
        uint64_t transaction=remote_getClass(proc,"CATransaction");
        uint64_t invoke=remote_sel(proc,"invoke"),driver=gm_inv(b,seq,NULL,"makeObjectsPerformSelector:",@[GR_ARG(invoke)]),nilObject=0,timer=0;double interval=0.4;BOOL repeats=YES;
        if(!driver||![b readOnMain:driver selector:"invoke" argument:0])return @"Status bar: initial application failed.";
        if(!gr_call(b,remote_getClass(proc,"NSTimer"),"scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:",@[GR_ARG(interval),GR_ARG(driver),GR_ARG(invoke),GR_ARG(nilObject),GR_ARG(repeats)],&timer,8)||!timer)return @"Status bar: timer failed.";
        ig_put(proc,state,"timer",timer);uint64_t loop=[b readOnMain:remote_getClass(proc,"NSRunLoop") selector:"mainRunLoop" argument:0],mode=ig_string(proc,NSRunLoopCommonModes.UTF8String);BOOL common=ig_main_two_objects(b,loop,"addTimer:forMode:",timer,mode);ig_release(proc,mode);
        if(!common||b.failed)return @"Status bar: common-mode timer failed.";
        [b readOnMain:transaction selector:"flush" argument:0];installing=NO;
        return @"Status-bar colors applied to SpringBoard.";
    }@finally{
        if(installing){b.failed=NO;uint64_t app=[b readOnMain:remote_getClass(proc,"UIApplication") selector:"sharedApplication" argument:0];sb9_stop(b,app);}
        ig_msg(proc,pool,"drain",0,0);if(b.operations)[b send:b.operations selector:"performSelectorOnMainThread:withObject:waitUntilDone:" a:remote_sel(proc,"release") b:0 c:1];
    }
}
