// Image-clock adaptation inspired by tr3tol/FlexClock (GPL-3.0 source).
// Artwork is separate from the source license; see fc_artwork_NOTICE.txt.
#import <ImageIO/ImageIO.h>
#import "ClockArtwork.h"
#import "ClockLayout.h"
static uint64_t fc_key(RemoteCall*p){return remote_sel(p,"lara.flexclock.session.v1");}
static unsigned fc_gcd(unsigned a,unsigned b){while(b){unsigned t=a%b;a=b;b=t;}return a;}
static NSURL*fc_asset(NSString*glyph,BOOL animated){
    NSString*name=[NSString stringWithFormat:@"fc_anime_%@_%@",animated?@"a":@"s",glyph];
    NSURL*url=[NSBundle.mainBundle URLForResource:name withExtension:@"gif"];if(url)return url;
    return [NSBundle.mainBundle URLForResource:name withExtension:@"gif" subdirectory:@"Resources/FlexClock"];
}
static uint64_t fc_png_image(IGDiagnosticBridge*b,CGImageRef original,NSArray<NSNumber*>*tint){
    CGImageRef cg=tint?LaraClockTintImage(original,tint[0].doubleValue,tint[1].doubleValue,tint[2].doubleValue):CGImageRetain(original);if(!cg)return 0;
    NSMutableData*png=[NSMutableData data];CGImageDestinationRef dest=CGImageDestinationCreateWithData((__bridge CFMutableDataRef)png,CFSTR("public.png"),1,NULL);if(!dest){CGImageRelease(cg);return 0;}
    CGImageDestinationAddImage(dest,cg,NULL);CGImageRelease(cg);BOOL encoded=CGImageDestinationFinalize(dest);CFRelease(dest);if(!encoded||!png.length||png.length>4*1024*1024)return 0;
    NSUInteger length=png.length;uint64_t bytes=RemoteArbCall(b.proc,malloc,length),data=0;if(!bytes)return 0;
    @try{if([b.proc remote_write:bytes from:png.bytes size:length])gr_call(b,remote_getClass(b.proc,"NSData"),"dataWithBytes:length:",@[GR_ARG(bytes),GR_ARG(length)],&data,8);}
    @finally{RemoteArbCall(b.proc,free,bytes);}
    return data?[b readOnMain:remote_getClass(b.proc,"UIImage") selector:"imageWithData:" argument:data]:0;
}
static uint64_t fc_glyph(IGDiagnosticBridge*b,NSString*glyph,BOOL animated,double*aspect,NSArray<NSNumber*>*tint){
    NSURL*url=fc_asset(glyph,animated);if(!url)return 0;CGImageSourceRef source=CGImageSourceCreateWithURL((__bridge CFURLRef)url,NULL);if(!source)return 0;
    uint64_t result=0;
    @try{
        size_t count=animated?CGImageSourceGetCount(source):1;if(!count||count>128)return 0;
        NSMutableArray<NSNumber*>*delays=[NSMutableArray array];unsigned quantum=0,total=0;
        for(size_t i=0;i<count;i++){
            NSDictionary*props=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,i,NULL));NSDictionary*gif=props[(__bridge NSString*)kCGImagePropertyGIFDictionary];
            double seconds=[gif[(__bridge NSString*)kCGImagePropertyGIFUnclampedDelayTime] doubleValue];if(seconds<=0)seconds=[gif[(__bridge NSString*)kCGImagePropertyGIFDelayTime] doubleValue];if(seconds<0.02)seconds=0.1;
            unsigned ms=(unsigned)llround(fmin(10,seconds)*1000);[delays addObject:@(ms)];total+=ms;quantum=quantum?fc_gcd(quantum,ms):ms;
        }
        if(!quantum)quantum=100;if(total/quantum>400)quantum=(unsigned)ceil(total/400.0);
        uint64_t frames=gt_array(b),first=0;double duration=0;
        for(size_t i=0;i<count;i++){
            CGImageRef cg=CGImageSourceCreateImageAtIndex(source,i,NULL);if(!cg)return 0;
            if(!i){*aspect=(double)CGImageGetWidth(cg)/fmax(1,CGImageGetHeight(cg));}
            uint64_t image=fc_png_image(b,cg,tint);CGImageRelease(cg);if(!image)return 0;if(!first)first=image;
            unsigned repeats=MAX(1,(unsigned)llround(delays[i].doubleValue/quantum));duration+=repeats*quantum/1000.0;
            for(unsigned j=0;j<repeats;j++)[b send:frames selector:"addObject:" a:image b:0 c:0];
        }
        if(count==1)return first;
        if(!gr_call(b,remote_getClass(b.proc,"UIImage"),"animatedImageWithImages:duration:",@[GR_ARG(frames),GR_ARG(duration)],&result,8))return 0;return result;
    }@finally{CFRelease(source);}
}
static BOOL fc_stop(IGDiagnosticBridge*b,uint64_t app){
    uint64_t state=RemoteArbCall(b.proc,objc_getAssociatedObject,app,fc_key(b.proc));if(!state)return YES;
    uint64_t timer=ig_diag_value(b,state,"timer"),overlay=ig_diag_value(b,state,"overlay"),seen=ig_diag_value(b,state,"seen");if(timer)[b readOnMain:timer selector:"invalidate" argument:0];if(overlay)[b readOnMain:overlay selector:"removeFromSuperview" argument:0];
    uint64_t layers=[b readOnMain:seen selector:"allObjects" argument:0],n=[b send:layers selector:"count" a:0 b:0 c:0];if(n>4096)return NO;
    uint64_t key=ig_string(b.proc,"lara.flexclock.stockTime.v1");for(uint64_t i=0;i<n&&!b.failed;i++){uint64_t layer=[b send:layers selector:"objectAtIndex:" a:i b:0 c:0];[b readOnMain:layer selector:"removeAnimationForKey:" argument:key];}ig_release(b.proc,key);
    if(b.failed)return NO;RemoteArbCall(b.proc,objc_setAssociatedObject,app,fc_key(b.proc),0,OBJC_ASSOCIATION_RETAIN_NONATOMIC);return YES;
}
static uint64_t fc_target(IGDiagnosticBridge*b,uint64_t seq,uint64_t slot,const char*cls,const char*sel,NSArray*args){
    uint64_t nilObject=0,inv=gm_inv(b,0,cls,sel,args),target=gm_inv(b,inv,NULL,"setTarget:",@[GR_ARG(nilObject)]);
    return inv&&target&&gm_feed(b,seq,target,slot,2)&&gm_append(b,seq,target,0)?inv:0;
}
static BOOL fc_center_row(IGDiagnosticBridge*b,uint64_t overlay,uint64_t row,double width,double height,double offset){
    BOOL no=NO;if(!gr_call(b,row,"setTranslatesAutoresizingMaskIntoConstraints:",@[GR_ARG(no)],NULL,0))return NO;
    uint64_t constraints=gt_array(b);const char*anchors[]={"centerXAnchor","centerYAnchor","widthAnchor","heightAnchor"};
    for(unsigned i=0;i<4;i++){
        uint64_t a=[b readOnMain:row selector:anchors[i] argument:0],constraint=0;
        if(i<2){uint64_t other=[b readOnMain:overlay selector:anchors[i] argument:0];double value=i?offset:0;if(!gr_call(b,a,"constraintEqualToAnchor:constant:",@[GR_ARG(other),GR_ARG(value)],&constraint,8))return NO;}
        else{double value=i==2?width:height;if(!gr_call(b,a,"constraintEqualToConstant:",@[GR_ARG(value)],&constraint,8))return NO;}
        if(!constraint)return NO;[b send:constraints selector:"addObject:" a:constraint b:0 c:0];
    }
    return [b readOnMain:remote_getClass(b.proc,"NSLayoutConstraint") selector:"activateConstraints:" argument:constraints]&&!b.failed;
}
static BOOL fc_build(IGDiagnosticBridge*b,uint64_t seq,uint64_t app,uint64_t state,uint64_t digits,NSArray<NSNumber*>*views){
    RemoteCall*p=b.proc;uint64_t bytes=RemoteArbCall(p,malloc,256);if(!bytes)return NO;uint8_t zeros[256]={0};[p remote_write:bytes from:zeros size:256];NSUInteger length=256;BOOL freeWhenDone=YES;uint64_t data=0;
    if(!gr_call(b,remote_getClass(p,"NSData"),"dataWithBytesNoCopy:length:freeWhenDone:",@[GR_ARG(bytes),GR_ARG(length),GR_ARG(freeWhenDone)],&data,8)||!data){RemoteArbCall(p,free,bytes);return NO;}ig_put(p,state,"buffer",data);
    uint64_t transaction=remote_getClass(p,"CATransaction");BOOL yes=YES,no=NO;BOOL ok=gm_step(b,seq,transaction,"begin",@[],0)&&gm_step(b,seq,transaction,"setDisableActions:",@[GR_ARG(yes)],0);
    uint64_t formatter=gr_new(b,"NSDateFormatter","init",@[]),format=ig_string(p,views.count==6?"HHmmss":"HHmm"),localeId=ig_string(p,"en_US_POSIX"),locale=gr_new(b,"NSLocale","initWithLocaleIdentifier:",@[GR_ARG(localeId)]);ig_release(p,localeId);
    [b readOnMain:formatter selector:"setLocale:" argument:locale];[b readOnMain:formatter selector:"setDateFormat:" argument:format];ig_release(p,format);ig_put(p,state,"formatter",formatter);
    ok=ok&&gm_step(b,seq,remote_getClass(p,"NSDate"),"date",@[],bytes);
    uint64_t nilObject=0,string=gm_inv(b,formatter,NULL,"stringFromDate:",@[GR_ARG(nilObject)]);ok=ok&&gm_feed(b,seq,string,bytes,2)&&gm_append(b,seq,string,bytes+8);
    for(NSUInteger i=0;i<views.count&&ok;i++){
        uint64_t view=views[i].unsignedLongLongValue,context=ig_msg(p,remote_getClass(p,"NSMutableDictionary"),"dictionary",0,0);NSRange range=NSMakeRange(i,1);NSUInteger zero=0;
        ok=gm_dynamic(b,seq,bytes+8,"NSString","substringWithRange:",@[GR_ARG(range)],bytes+16)&&gm_dynamic(b,seq,bytes+16,"NSString","integerValue",@[],bytes+24);
        uint64_t select=gm_inv(b,digits,NULL,"objectAtIndex:",@[GR_ARG(zero)]);ok=ok&&gm_feed(b,seq,select,bytes+24,2)&&gm_append(b,seq,select,bytes+32)&&gt_store(b,seq,context,"candidate",bytes+32);
        ok=ok&&gm_step(b,seq,view,"image",@[],bytes+40)&&gt_store(b,seq,context,"current",bytes+40);
        uint64_t predicate=sl_predicate(b,"current != candidate",0),empty=gt_array(b),change=gt_array(b),choices=gt_array(b);
        ok=ok&&predicate&&sl_argument(b,change,view,"setImage:",bytes+32);
        [b send:choices selector:"addObject:" a:empty b:0 c:0];[b send:choices selector:"addObject:" a:change b:0 c:0];
        ok=ok&&gm_step(b,seq,predicate,"evaluateWithObject:",@[GR_ARG(context)],bytes+200)&&gt_choose(b,seq,bytes+200,choices,bytes+56);
    }
    // Search the currently instantiated CoverSheet tree every tick, including
    // after lock-screen recreation. The stock date is deliberately untouched.
    const char*windows[]={"SBCoverSheetWindow"},*hosts[]={"CSProminentDisplayView"};uint64_t rootPred=sl_classes(b,windows,1),hostPred=sl_classes(b,hosts,1),valid=sl_predicate(b,"timeView != nil",0),all=gt_array(b),flatten=ig_string(p,"@unionOfArrays.subviews");
    ok=ok&&gm_step(b,seq,all,"removeAllObjects",@[],0)&&gm_step(b,seq,app,"windows",@[],bytes)&&gm_dynamic(b,seq,bytes,"NSArray","filteredArrayUsingPredicate:",@[GR_ARG(rootPred)],bytes);
    for(unsigned depth=0;depth<16&&ok;depth++)ok=sl_argument(b,seq,all,"addObjectsFromArray:",bytes)&&gm_dynamic(b,seq,bytes,"NSArray","valueForKeyPath:",@[GR_ARG(flatten)],bytes);ig_release(p,flatten);
    ok=ok&&gm_step(b,seq,all,"filteredArrayUsingPredicate:",@[GR_ARG(hostPred)],bytes)&&gm_dynamic(b,seq,bytes,"NSArray","filteredArrayUsingPredicate:",@[GR_ARG(valid)],bytes)&&gm_dynamic(b,seq,bytes,"NSArray","count",@[],bytes+24);
    uint64_t countContext=ig_msg(p,remote_getClass(p,"NSMutableDictionary"),"dictionary",0,0),box=gm_inv(b,remote_getClass(p,"NSNumber"),NULL,"numberWithUnsignedInteger:",@[[NSData dataWithBytes:&(NSUInteger){0} length:sizeof(NSUInteger)]]);
    ok=ok&&gm_feed(b,seq,box,bytes+24,2)&&gm_append(b,seq,box,bytes+32)&&gt_store(b,seq,countContext,"hostMatches",bytes+32);
    uint64_t present=sl_predicate(b,"hostMatches > 0",0),show=gt_array(b),hide=gt_array(b),choices=gt_array(b),overlay=ig_diag_value(b,state,"overlay"),seen=ig_diag_value(b,state,"seen");
    ok=ok&&gm_step(b,hide,overlay,"setHidden:",@[GR_ARG(yes)],0);
    ok=ok&&gm_dynamic(b,show,bytes,"NSArray","firstObject",@[],bytes+16)&&gm_dynamic(b,show,bytes+16,"CSProminentDisplayView","timeView",@[],bytes+24)&&gm_dynamic(b,show,bytes+24,"UIView","layer",@[],bytes+32)&&sl_argument(b,show,seen,"addObject:",bytes+32);
    uint64_t hold=ig_diag_value(b,state,"hold"),holdKey=ig_string(p,"lara.flexclock.stockTime.v1");ok=ok&&gm_dynamic(b,show,bytes+32,"CALayer","addAnimation:forKey:",@[GR_ARG(hold),GR_ARG(holdKey)],0);ig_release(p,holdKey);
    CGRect rect=CGRectZero;uint64_t convert=fc_target(b,show,bytes+16,"CSProminentDisplayView","convertRect:fromView:",@[GR_ARG(rect),GR_ARG(nilObject)]),frame=gm_inv(b,overlay,NULL,"setFrame:",@[GR_ARG(rect)]);
    ok=ok&&gm_dynamic(b,show,bytes+24,"UIView","bounds",@[],bytes+40)&&gm_feed(b,show,convert,bytes+40,2)&&gm_feed(b,show,convert,bytes+24,3)&&gm_append(b,show,convert,bytes+40)&&gm_feed(b,show,frame,bytes+40,2)&&gm_append(b,show,frame,0);
    ok=ok&&gm_dynamic(b,show,bytes+16,"UIView","addSubview:",@[GR_ARG(overlay)],0)&&gm_step(b,show,overlay,"setHidden:",@[GR_ARG(no)],0)&&gm_step(b,show,overlay,"layoutIfNeeded",@[],0);
    [b send:choices selector:"addObject:" a:hide b:0 c:0];[b send:choices selector:"addObject:" a:show b:0 c:0];
    ok=ok&&gm_step(b,seq,present,"evaluateWithObject:",@[GR_ARG(countContext)],bytes+208)&&gt_choose(b,seq,bytes+208,choices,bytes+120);
    return ok&&gm_step(b,seq,transaction,"commit",@[],0)&&gm_step(b,seq,transaction,"flush",@[],0);
}
NSString *lara_flexclock(RemoteCall*proc,bool enabled,bool animated,double height,double offset,NSString*tintHex,bool seconds){
    NSArray*palette=tintHex?sb_parse_hex(tintHex):nil;if(tintHex&&!palette)return @"Anime Clock: invalid tint color.";
    if(!proc)return @"Anime Clock: RemoteCall is not ready.";if(!isfinite(height)||height<40||height>200||!isfinite(offset)||offset< -100||offset>140)return @"Anime Clock: invalid size/offset.";
    IGDiagnosticBridge*b=[IGDiagnosticBridge new];b.proc=proc;b.selectors=[NSMutableDictionary dictionary];uint64_t pool=ig_msg(proc,ig_msg(proc,remote_getClass(proc,"NSAutoreleasePool"),"alloc",0,0),"init",0,0);b.operations=ig_msg(proc,ig_msg(proc,remote_getClass(proc,"NSMutableArray"),"alloc",0,0),"init",0,0);BOOL installing=NO;
    @try{
        uint64_t app=[b readOnMain:remote_getClass(proc,"UIApplication") selector:"sharedApplication" argument:0];if(!app||!fc_stop(b,app))return @"Anime Clock: could not restore the previous session.";if(!enabled)return @"Anime Clock removed; native time rendering restored. Date was unchanged.";
        if(!remote_getClass(proc,"CSProminentDisplayView")||!remote_getClass(proc,"CSProminentTimeView"))return @"Anime Clock: native clock classes unavailable.";
        uint64_t digits=gt_array(b),colon=0;double aspect[11]={0};
        for(unsigned i=0;i<11;i++){uint64_t image=fc_glyph(b,i<10?[NSString stringWithFormat:@"%u",i]:@"colon",animated,&aspect[i],palette);if(!image)return [NSString stringWithFormat:@"Anime Clock: could not load glyph %u.",i];if(i<10)[b send:digits selector:"addObject:" a:image b:0 c:0];else colon=image;}
        uint64_t state=ig_msg(proc,remote_getClass(proc,"NSMutableDictionary"),"dictionary",0,0),overlay=gr_new(b,"UIView","init",@[]),row=gr_new(b,"UIView","init",@[]),seen=ig_msg(proc,remote_getClass(proc,"NSHashTable"),"weakObjectsHashTable",0,0);
        if(!overlay||!row||!seen)return @"Anime Clock: view allocation failed.";
        ig_put(proc,state,"overlay",overlay);ig_put(proc,state,"seen",seen);ig_put(proc,state,"digits",digits);ig_put(proc,state,"colon",colon);
        RemoteArbCall(proc,objc_setAssociatedObject,app,fc_key(proc),state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);installing=YES;
        gr_values(b,overlay,@{@"hidden":@YES,@"userInteractionEnabled":@NO,@"clipsToBounds":@NO});gr_values(b,row,@{@"userInteractionEnabled":@NO});[b readOnMain:overlay selector:"addSubview:" argument:row];
        LarpClockLayout layout=LarpClockMakeLayout(height,UIScreen.mainScreen.bounds.size.width-32,aspect[0],aspect[10],seconds);
        if(!layout.height)return @"Anime Clock: invalid layout.";
        height=layout.height;
        NSMutableArray<NSNumber*>*views=[NSMutableArray array];double x=0,spacing=layout.spacing;
        for(unsigned i=0;i<layout.glyphCount;i++){
            BOOL isColon=i==2||(seconds&&i==5);uint64_t first=isColon?colon:[b send:digits selector:"objectAtIndex:" a:0 b:0 c:0],view=gr_new(b,"UIImageView","initWithImage:",@[GR_ARG(first)]);double width=height*aspect[isColon?10:0];CGRect frame=CGRectMake(x,0,width,height);
            if(!view||!gr_call(b,view,"setFrame:",@[GR_ARG(frame)],NULL,0))return @"Anime Clock: glyph view failed.";
            gr_values(b,view,@{@"contentMode":@1,@"userInteractionEnabled":@NO});uint64_t layer=[b readOnMain:view selector:"layer" argument:0],nearest=ig_string(proc,"nearest");[b readOnMain:layer selector:"setMagnificationFilter:" argument:nearest];[b readOnMain:layer selector:"setMinificationFilter:" argument:nearest];ig_release(proc,nearest);
            [b readOnMain:row selector:"addSubview:" argument:view];if(!isColon)[views addObject:@(view)];x+=width+spacing;
        }
        if(!fc_center_row(b,overlay,row,x-spacing,height,offset))return @"Anime Clock: layout constraints failed.";
        uint64_t path=ig_string(proc,"opacity"),hold=ig_msg(proc,remote_getClass(proc,"CABasicAnimation"),"animationWithKeyPath:",path,0);ig_release(proc,path);
        uint64_t settings=ig_msg(proc,remote_getClass(proc,"NSMutableDictionary"),"dictionary",0,0),fill=ig_string(proc,"both");ig_put(proc,settings,"fromValue",ig_number(proc,0));ig_put(proc,settings,"toValue",ig_number(proc,0));ig_put(proc,settings,"duration",ig_number(proc,1));ig_put(proc,settings,"speed",ig_number(proc,0));ig_put(proc,settings,"timeOffset",ig_number(proc,0.5));ig_put(proc,settings,"removedOnCompletion",ig_number(proc,0));ig_put(proc,settings,"fillMode",fill);ig_release(proc,fill);
        [b readOnMain:hold selector:"setValuesForKeysWithDictionary:" argument:settings];ig_put(proc,state,"hold",hold);
        uint64_t seq=gt_array(b);ig_put(proc,state,"sequence",seq);if(!fc_build(b,seq,app,state,digits,views)||b.failed)return [NSString stringWithFormat:@"Anime Clock: native update sequence failed (%@).",b.failureReason?:@"signature/layout"];
        uint64_t invoke=remote_sel(proc,"invoke"),driver=gm_inv(b,seq,NULL,"makeObjectsPerformSelector:",@[GR_ARG(invoke)]),nilObject=0,timer=0;double interval=0.5;BOOL repeats=YES;
        if(!driver||![b readOnMain:driver selector:"invoke" argument:0]||!gr_call(b,remote_getClass(proc,"NSTimer"),"scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:",@[GR_ARG(interval),GR_ARG(driver),GR_ARG(invoke),GR_ARG(nilObject),GR_ARG(repeats)],&timer,8)||!timer)return @"Anime Clock: timer setup failed.";
        ig_put(proc,state,"timer",timer);uint64_t loop=[b readOnMain:remote_getClass(proc,"NSRunLoop") selector:"mainRunLoop" argument:0],mode=ig_string(proc,NSRunLoopCommonModes.UTF8String);BOOL common=ig_main_two_objects(b,loop,"addTimer:forMode:",timer,mode);ig_release(proc,mode);if(!common||b.failed)return @"Anime Clock: run-loop setup failed.";
        installing=NO;return @"Anime clock applied.";
    }@finally{
        if(installing){b.failed=NO;uint64_t app=[b readOnMain:remote_getClass(proc,"UIApplication") selector:"sharedApplication" argument:0];fc_stop(b,app);}
        ig_msg(proc,pool,"drain",0,0);if(b.operations)[b send:b.operations selector:"performSelectorOnMainThread:withObject:waitUntilDone:" a:remote_sel(proc,"release") b:0 c:1];
    }
}

