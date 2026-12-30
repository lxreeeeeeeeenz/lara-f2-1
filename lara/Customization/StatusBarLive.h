// Re-resolve the native status hierarchy on every tick: SB swaps STUI views
// during app/Home transitions. Never keep only the apply-time glyph pointers.
static uint64_t sl_predicate(IGDiagnosticBridge*b,const char*format,uint64_t argument){
    uint64_t text=ig_string(b.proc,format),args=gt_array(b),pred=0;
    if(argument)[b send:args selector:"addObject:" a:argument b:0 c:0];
    BOOL ok=gr_call(b,remote_getClass(b.proc,"NSPredicate"),"predicateWithFormat:argumentArray:",@[GR_ARG(text),GR_ARG(args)],&pred,8);ig_release(b.proc,text);return ok?pred:0;
}
static uint64_t sl_classes(IGDiagnosticBridge*b,const char**names,unsigned count){
    uint64_t list=gt_array(b);for(unsigned i=0;i<count;i++){uint64_t cls=remote_getClass(b.proc,names[i]);if(cls)[b send:list selector:"addObject:" a:cls b:0 c:0];}return sl_predicate(b,"class IN %@",list);
}
static BOOL sl_argument(IGDiagnosticBridge*b,uint64_t seq,uint64_t target,const char*sel,uint64_t slot){
    uint64_t nilObject=0,inv=gm_inv(b,target,NULL,sel,@[GR_ARG(nilObject)]);return inv&&gm_feed(b,seq,inv,slot,2)&&gm_append(b,seq,inv,0);
}
static BOOL sl_set_filters(IGDiagnosticBridge*b,uint64_t seq,uint64_t layerSlot,uint64_t filtersSlot){
    uint64_t nilObject=0,inv=gm_inv(b,0,"CALayer","setFilters:",@[GR_ARG(nilObject)]),target=gm_inv(b,inv,NULL,"setTarget:",@[GR_ARG(nilObject)]);
    return inv&&target&&gm_feed(b,seq,target,layerSlot,2)&&gm_append(b,seq,target,0)&&gm_feed(b,seq,inv,filtersSlot,2)&&gm_append(b,seq,inv,0);
}
static BOOL sl_build(IGDiagnosticBridge*b,uint64_t seq,uint64_t app,uint64_t state,NSDictionary*colors){
    RemoteCall*p=b.proc;uint64_t bytes=RemoteArbCall(p,malloc,128);if(!bytes)return NO;uint8_t zero[128]={0};[p remote_write:bytes from:zero size:128];
    NSUInteger length=128;BOOL freeWhenDone=YES;uint64_t buffer=0;
    if(!gr_call(b,remote_getClass(p,"NSData"),"dataWithBytesNoCopy:length:freeWhenDone:",@[GR_ARG(bytes),GR_ARG(length),GR_ARG(freeWhenDone)],&buffer,8)||!buffer){RemoteArbCall(p,free,bytes);return NO;}ig_put(p,state,"buffer",buffer);
    uint64_t all=gt_array(b),seen=ig_msg(p,remote_getClass(p,"NSHashTable"),"weakObjectsHashTable",0,0);ig_put(p,state,"seen",seen);if(!seen)return NO;
    const char*roots[]={"SBStatusBarWindow","SBStatusBarReusePoolWindow","UIStatusBarWindow","_UIStatusBarWindow"};uint64_t rootPredicate=sl_classes(b,roots,4),transaction=remote_getClass(p,"CATransaction");BOOL disabled=YES;
    BOOL ok=rootPredicate&&gm_step(b,seq,transaction,"begin",@[],0)&&gm_step(b,seq,transaction,"setDisableActions:",@[GR_ARG(disabled)],0);
    ok=ok&&gm_step(b,seq,all,"removeAllObjects",@[],0)&&gm_step(b,seq,app,"windows",@[],bytes)&&gm_dynamic(b,seq,bytes,"NSArray","filteredArrayUsingPredicate:",@[GR_ARG(rootPredicate)],bytes);
    uint64_t flatten=ig_string(p,"@unionOfArrays.subviews");
    for(unsigned depth=0;depth<12&&ok;depth++){
        ok=sl_argument(b,seq,all,"addObjectsFromArray:",bytes)&&gm_dynamic(b,seq,bytes,"NSArray","valueForKeyPath:",@[GR_ARG(flatten)],bytes);
    }ig_release(p,flatten);
    const char*wifi[]={"STUIStatusBarWifiSignalView","STUIStatusBarWifiSignalIconView","_UIStatusBarWifiSignalView"};
    const char*cell[]={"STUIStatusBarCellularSignalView","STUIStatusBarCellularFlatSignalView","STUIStatusBarCellularSmallSignalView","STUIStatusBarDualCellularSignalView","_UIStatusBarCellularSignalView","_UIStatusBarDualCellularSignalView"};
    const char*network[]={"STUIStatusBarCellularNetworkTypeView","_UIStatusBarCellularNetworkTypeView"};
    const char*battery[]={"STUIStatusBarStaticBatteryView"};
    const char**classes[]={wifi,cell,network,battery};unsigned counts[]={3,6,2,1};NSArray*kinds=@[@"wifi",@"cellular",@"network",@"battery"];
    uint64_t noOwned=sl_predicate(b,"NOT (name BEGINSWITH 'lara.statusColors.')",0),notNull=sl_predicate(b,"SELF != %@",ig_msg(p,remote_getClass(p,"NSNull"),"null",0,0));
    uint64_t padding=gt_array(b),dummy=gr_new(b,"CALayer","init",@[]),empty=gt_array(b);if(!dummy||!noOwned||!notNull)return NO;
    [b readOnMain:dummy selector:"setFilters:" argument:empty];for(unsigned i=0;i<8;i++)[b send:padding selector:"addObject:" a:dummy b:0 c:0];ig_put(p,state,"dummy",dummy);
    for(unsigned kind=0;kind<4&&ok;kind++){
        uint64_t pred=sl_classes(b,classes[kind],counts[kind]),matrix=0,filter=sb9_filter(b,kinds[kind],colors[kinds[kind]],&matrix);if(!pred||!filter)return NO;
        ok=gm_step(b,seq,all,"filteredArrayUsingPredicate:",@[GR_ARG(pred)],bytes+16);
        if(kind==3){
            uint64_t parts=gt_array(b);ok=ok&&gm_step(b,seq,parts,"removeAllObjects",@[],0);
            const char*names[]={"bodyLayer","pinLayer","percentFillLayer"};for(unsigned j=0;j<3&&ok;j++){
                uint64_t key=ig_string(p,names[j]);ok=gm_dynamic(b,seq,bytes+16,"NSArray","valueForKey:",@[GR_ARG(key)],bytes+24)&&gm_dynamic(b,seq,bytes+24,"NSArray","filteredArrayUsingPredicate:",@[GR_ARG(notNull)],bytes+24)&&sl_argument(b,seq,parts,"addObjectsFromArray:",bytes+24);ig_release(p,key);
            }ok=ok&&gm_step(b,seq,parts,"self",@[],bytes+24);
        }else{uint64_t key=ig_string(p,"layer");ok=ok&&gm_dynamic(b,seq,bytes+16,"NSArray","valueForKey:",@[GR_ARG(key)],bytes+24);ig_release(p,key);}
        ok=ok&&gm_dynamic(b,seq,bytes+24,"NSArray","arrayByAddingObjectsFromArray:",@[GR_ARG(padding)],bytes+32);
        for(NSUInteger i=0;i<8&&ok;i++){
            // Padding makes bounded unrolled indexing safe even with zero views.
            ok=gm_dynamic(b,seq,bytes+32,"NSArray","objectAtIndex:",@[GR_ARG(i)],bytes+40)&&sl_argument(b,seq,seen,"addObject:",bytes+40);
            const char*filterField[]={"filters"};uint64_t keys=ig_diag_keys(b,filterField,1),filterKey=ig_string(p,"filters");
            ok=ok&&gm_dynamic(b,seq,bytes+40,"CALayer","dictionaryWithValuesForKeys:",@[GR_ARG(keys)],bytes+48)&&gm_dynamic(b,seq,bytes+48,"NSDictionary","objectForKey:",@[GR_ARG(filterKey)],bytes+56);ig_release(p,filterKey);
            uint64_t arrayClass=remote_getClass(p,"NSArray"),choices=gt_array(b),null=ig_msg(p,remote_getClass(p,"NSNull"),"null",0,0);
            [b send:choices selector:"addObject:" a:empty b:0 c:0];[b send:choices selector:"addObject:" a:null b:0 c:0];
            ok=ok&&gm_dynamic(b,seq,bytes+56,"NSObject","isKindOfClass:",@[GR_ARG(arrayClass)],bytes+64);
            NSUInteger one=1,index=0;uint64_t replace=gm_inv(b,choices,NULL,"replaceObjectAtIndex:withObject:",@[GR_ARG(one),GR_ARG(null)]),select=gm_inv(b,choices,NULL,"objectAtIndex:",@[GR_ARG(index)]);
            ok=ok&&gm_feed(b,seq,replace,bytes+56,3)&&gm_append(b,seq,replace,0)&&gm_feed(b,seq,select,bytes+64,2)&&gm_append(b,seq,select,bytes+72);
            ok=ok&&gm_dynamic(b,seq,bytes+72,"NSArray","filteredArrayUsingPredicate:",@[GR_ARG(noOwned)],bytes+80)&&gm_dynamic(b,seq,bytes+80,"NSArray","arrayByAddingObject:",@[GR_ARG(filter)],bytes+88)&&sl_set_filters(b,seq,bytes+40,bytes+88);
        }
    }
    return ok&&gm_step(b,seq,transaction,"commit",@[],0)&&gm_step(b,seq,transaction,"flush",@[],0);
}
