"""Builds our own police cars out of the parts of the game: policecommand/vehicles/<model>/<name>.pc and info_<name>.json
Starts from an official configuration, swaps slots, and writes every slot that is then really there. Run carparts check afterwards."""
import json,os,sys
import carparts as c
OUT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','..','policecommand','vehicles')
def merge(*l):
    r={}
    for d in l: r.update(d)
    return r
def take(model,conf,rx):
    import re
    return {p.split('/')[-2]:part for p,s,part,d,ch in c.build(model,c.pc(model,conf),[]) if p!='/' and re.search(rx,p.split('/')[-2])}
def make(model,name,base,swap,_,vars_,info): # the paint comes from the defaultPaintName1 to 3 of the info file, as in the game
    want=c.flat(c.pc(model,base)); want={k.split('/')[-2] if '/' in k else k:v for k,v in want.items()}
    want.update(swap); err=[]
    root=next(k for k,p in c.db(model).items() if 'main' in c.types(p) and p['_file'].startswith('vehicles/'+model+'/'))
    tree=c.build(model,{'mainPartName':root,'parts':want},err)
    err=[e for e in err if 'no such slot' not in e or any(' = '+str(v) in e and k in e for k,v in swap.items() if v)]
    parts={p.split('/')[-2]:part for p,s,part,d,ch in tree if p!='/'}
    pc={'format':2,'model':model,'mainPartName':root,'parts':dict(sorted(parts.items())),'vars':vars_}
    os.makedirs(os.path.join(OUT,model),exist_ok=True)
    f=os.path.join(OUT,model,name)
    open(f+'.pc','w',newline='\n').write(json.dumps(pc,indent=2))
    i=merge({'Config Type':'Police','Fuel Type':'Gasoline','Propulsion':'ICE','Population':1},info)
    i['Weight/Power']=round(i['Weight']/i['Power'],2)
    open(os.path.join(OUT,model,'info_'+name+'.json'),'w',newline='\n').write(json.dumps(i,indent=2))
    print(model,name,len(parts),'slots',*(['\n   !! '+e for e in err]))

BULL={'pickup_bumper_F':'pickup_bumper_F_alt','pickup_bumper_accessory_F':'pickup_bullbar','pickup_bullbar_accessory':'pickup_bullbar_roundlights','pickup_licenseplate_F':'','pickup_lip_F':'','pickup_licenseplate_F_bullbar':'pickup_licenseplate_F_bullbar',
 'pickup_trim_bumper_F':'pickup_trim_bumper_F','pickup_bumper_guards_F':'pickup_bumper_guards_F'}
# everything in front of the cab like the official ranger pickup, whose livery is made for it
FRONT=take('pickup','d10_4wd_parkranger','^pickup_(radsupport|fascia|grillebars|lettering_grille|signal|headlight|valance|bumper|trim_bumper|bullbar|licenseplate|lip|fender|innerfender|hood|door_F|mirror|doorhandle_F|taillight|taillightguard|interior$|interior_acc|shifter|seat_F$|police|steer$|spotlight|lightbar|tailgate|lettering$)|soundscape|^us_lightbar|^lightbar')
WHEELS=take('pickup','d10_4wd_parkranger','^(wheel_|tire_|hubcap_|trimring_|pickup_coilover_IFS|pickup_spring_R|pickup_shock_R|pickup_differential_R|pickup_hub)')
V8S={'pickup_engine':'pickup_engine_v8_5.5','pickup_enginemounts':'pickup_enginemounts_heavy','pickup_oilpan_v8':'pickup_oilpan_v8_race','pickup_intake_v8':'pickup_supercharger_v8_stage2','pickup_header_v8':'pickup_header_v8_race','pickup_engine_v8_ecu':'pickup_engine_v8_ecu_race',
 'pickup_engine_v8_internals':'pickup_engine_v8_internals_heavy','pickup_radiator':'pickup_radiator_race','roamer_radiator':'roamer_radiator_race','pickup_transmission':'pickup_transmission_4A','pickup_converter':'pickup_converter_heavy','n2o_system':''}
BRAKES={'pickup_brake_F':'pickup_brake_F','pickup_brake_R':'pickup_brake_R','brakepad_F':'brakepad_F_sport','brakepad_R':'brakepad_R_sport'}
LED={'us_lightbar':'us_lightbar_led','lightbar_pattern':'lightbar_pattern_police_standard','lightbar_color_L':'lightbar_color_L_white','lightbar_color_R':'lightbar_color_R_white'}
if __name__=='__main__':
    make('pickup','bfs_police_ext','d15_ext_4wd_A',merge(FRONT,WHEELS,BRAKES,{'pickup_intake_v8':'pickup_intake_v8_sport','pickup_engine':'pickup_engine_v8_5.5','pickup_header_v8':'pickup_header_v8_race','pickup_engine_v8_ecu':'pickup_engine_v8_ecu_sport','pickup_converter':'pickup_converter_heavy',
        'pickup_lettering_facelift':'','pickup_lettering_fender':'','pickup_ESC':'','pickup_runningboard_ext':'','pickup_lightbar':'pickup_lightbar_police','paint_design':'pickup_skin_parkranger','pickup_radiator':'pickup_radiator_race'}),
        None,{'$tirepressure_F':28,'$tirepressure_R':28,'$headlightPitchComp':0.1},
        {'defaultPaintName1':'White','defaultPaintName2':'White','defaultPaintName3':'Charcoal','Configuration':'Police Extended Cab 4x4 (A)','Description':'Extended cab patrol pickup with a bull bar, off-road tyres and a sport V8. Goes where the saloons get stuck.','Drivetrain':'4WD','Transmission':'Automatic','Induction Type':'NA','Body Style':'Pickup','Power':290,'Torque':440,'Weight':2460,'0-60 mph':8.2,'Top Speed':54,'Value':52000,'Years':{'min':1994,'max':1999}})
    make('pickup','bfs_police_crew','d15_crew_shortbed_4wd_A',merge(FRONT,WHEELS,BRAKES,V8S,{'pickup_lettering_facelift':'','pickup_lettering_fender':'','pickup_ESC':'','pickup_lightbar':'pickup_lightbar_police','paint_design':'pickup_skin_twotone',
        'pickup_doorhandle_RR':'pickup_doorhandle_RR','pickup_doorhandle_RL':'pickup_doorhandle_RL','pickup_exhaust_v8':'pickup_exhaust_v8'}),
        None,{'$tirepressure_F':30,'$tirepressure_R':30,'$headlightPitchComp':0.1,'$revLimiterRPM':6000},
        {'defaultPaintName1':'Black','defaultPaintName2':'White','defaultPaintName3':'Black','Configuration':'Police Crew Cab Supercharged 4x4 (A)','Description':'Full crew cab in black and white with a supercharged V8 and a bull bar. Four officers and two and a half tonnes of truck.','Drivetrain':'4WD','Transmission':'Automatic','Induction Type':'SC','Body Style':'Pickup','Power':440,'Torque':790,'Weight':2640,'0-60 mph':6.4,'Top Speed':60,'Value':71000,'Years':{'min':1994,'max':1999}})
    O=take('roamer','offroad','^(pickup_(suspension|hub|brake|wheeldata|spring|shock|swaybar|coilover|steering|differential|driveshaft|halfshafts)|wheel_|tire_|brakepad)')
    make('roamer','bfs_police_offroad','sheriff',merge(V8S,O,{'roamer_frame':'roamer_frame_heavy','roamer_snorkel':'roamer_snorkel','roamer_muffler':'roamer_muffler','pickup_exhaust_v8':'pickup_exhaust_v8','roamer_bumper_accessory_F':'roamer_bullbar','pickup_bullbar_accessory':'pickup_bullbar_roundlights',
        'roamer_fenderflare_FR':'roamer_fenderflare_FR','roamer_fenderflare_FL':'roamer_fenderflare_FL','roamer_fenderflare_RR':'roamer_fenderflare_RR','roamer_fenderflare_RL':'roamer_fenderflare_RL','roamer_taillightguard_R':'roamer_taillightguard_R','roamer_taillightguard_L':'roamer_taillightguard_L'}),
        None,{'$tirepressure_F':28,'$tirepressure_R':28,'$springheight_R':0.03,'$headlightPitchComp':0.4,'$revLimiterRPM':6000},
        {'defaultPaintName1':'White','Configuration':'Sheriff Off-Road Supercharged (A)','Description':'Lifted sheriff SUV on 33 inch off-road tyres with a bull bar, a snorkel and a supercharged V8.','Drivetrain':'4WD','Transmission':'Automatic','Induction Type':'SC','Body Style':'SUV','Power':440,'Torque':790,'Weight':2760,'0-60 mph':6.6,'Top Speed':58,'Value':74000,'Years':{'min':1992,'max':1997}})
    S={'sunburst2_engine_2_5_intake':'sunburst2_engine_2_5_intake_turbo_stage2','sunburst2_exhaust_turbo_race':'sunburst2_exhaust_turbo_race','sunburst2_engine_2_5_internals':'sunburst2_engine_2_5_internals_stage2','sunburst2_oilpan':'sunburst2_oilpan_race','sunburst2_enginemounts':'sunburst2_enginemounts_heavy',
        'sunburst2_engine_2_5_ecu':'sunburst2_engine_2_5_ecu_race','sunburst2_radiator':'sunburst2_radiator_race','sunburst2_finaldrive_F':'sunburst2_finaldrive_F_390','sunburst2_finaldrive_R':'sunburst2_finaldrive_R_390','sunburst2_brake_F':'sunburst2_brake_F_race','sunburst2_brake_R':'sunburst2_brake_R_race',
        'brakepad_F':'brakepad_F_race','brakepad_R':'brakepad_R_race','wheel_F_5':'hirochi_wheel_05a_18x8_F','tire_F_18x8':'tire_F_235_40_18_sport','tire_R_18x8':'tire_R_235_40_18_sport','sunburst2_strut_F':'sunburst2_strut_F_race','sunburst2_strut_R':'sunburst2_strut_R_race'}
    make('sunburst2','bfs_pursuit_custom','interceptor',S,None,merge(c.pc('sunburst2','interceptor')['vars'],{'$wastegateTarget':25,'$revLimiterRPM':7800,'$revLimiterCutTime':0.15}),
        {'defaultPaintName1':'Silica White','Configuration':'Custom Pursuit Stage 2 (DCT)','Description':'Widebody interceptor built by the police workshop: stage 2 turbo, race brakes and coilovers. Made to stay behind supercars.','Drivetrain':'AWD','Transmission':'DCT','Induction Type':'Turbo','Body Style':'Sedan','Power':600,'Torque':570,'Weight':1480,'0-60 mph':3.0,'Top Speed':80,'Value':96000,'Years':{'min':2014,'max':2019}})
    B=merge(take('bastion','battlehawk_A','^bastion_(engine|enginemounts|oilpan_v8|v8_intake|v8_internals|converter|radiator|brake_F|brake_R|spring|shock|swaybar)'),{'bastion_ecu_speedlimit':'bastion_ecu_speedlimit_off','bastion_v8_ecu':'bastion_v8_ecu_sport','bastion_transfer_case':'bastion_transfer_case_AWD',
        'bastion_finaldrive_F':'bastion_finaldrive_F_281','bastion_finaldrive_R':'bastion_finaldrive_R_281','wheel_F_5':'bruckell_wheel_02b_20x9_F','wheel_R_5':'bruckell_wheel_02b_20x9_R','bastion_DSE_drivemodes_default':'bastion_DSE_drivemodes_default_sport'})
    make('bastion','bfs_pursuit_custom','police_v8_awd_A',B,None,{'$headlightPitchComp':0.3},
        {'defaultPaintName1':'black_metal','Configuration':'Custom Pursuit Supercharged AWD (A)','Description':'Belasco patrol car with the 6.5 supercharged V8, all-wheel drive, big brakes and no speed limiter.','Drivetrain':'AWD','Transmission':'Automatic','Induction Type':'SC','Body Style':'Sedan','Power':715,'Torque':1015,'Weight':2230,'0-60 mph':3.7,'Top Speed':85,'Value':98000,'Years':{'min':2015,'max':2020}})
