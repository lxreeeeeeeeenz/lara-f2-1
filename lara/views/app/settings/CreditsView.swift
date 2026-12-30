//
//  CreditsView.swift
//  lara
//
//  Created by lunginspector on 5/9/26.
//

import SwiftUI

struct CreditsView: View {
    var body: some View {
        List {
                Section(header: HeaderLabel(text: "Better lara-f2", icon: "star.fill")) {
                    LinkCreditCell(name: "Eld3rly", description: "Maintainer & integrator of Better lara-f2 — connected and unified the base lara-f2 project, Terminus runtime, device-support fixes and community fork patches into one release", url: "https://github.com/Eld3rly") {
                        LinkCreditIcon(url: "https://github.com/Eld3rly.png")
                    }
                    Text(L("Maintained and integrated by Eld3rly: the base lara-f2 project, Terminus runtime, device fixes and community fork patches below were connected and unified into Better lara-f2."))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }.laraCardRow()
                Section(header: HeaderLabel(text: "Community contributors", icon: "person.3.fill")) {
                    LinkCreditCell(name: "Lumid-Off / Larp-iOS", description: "Customization suite: Gravity, Home Snow, Anime Clock, Dynamic Island Glow, status bar colors/clock, Icon Shapes, Saved Tweaks profile, Russian localization base and runtime tuning; connected and unified into Better lara-f2 by Eld3rly", url: "https://github.com/Lumid-Off/Larp-iOS") {
                        LinkCreditIcon(url: "https://github.com/Lumid-Off.png")
                    }
                    LinkCreditCell(name: "rodrise1337", description: "Larp runtime tuning (ANE model pace, RC watchdog, resume retry) and complete Russian localization", url: "https://github.com/rodrise1337") {
                        LinkCreditIcon(url: "https://github.com/rodrise1337.png")
                    }
                    LinkCreditCell(name: "Mak5er", description: "Saved Tweaks profile, two-phase respring-aware restore, Panic Guard, Backup Manager and profile export/import", url: "https://github.com/Mak5er") {
                        LinkCreditIcon(url: "https://github.com/Mak5er.png")
                    }
                    LinkCreditCell(name: "tr3tol", description: "FlexClock anime clock artwork/source used by the Anime Clock customization", url: "https://github.com/tr3tol") {
                        LinkCreditIcon(url: "https://github.com/tr3tol.png")
                    }
                    LinkCreditCell(name: "charlesqin7", description: "MTE IOMachPort unwrap and IOUserClient vtable validation", url: "https://github.com/charlesqin7") {
                        LinkCreditIcon(url: "https://github.com/charlesqin7.png")
                    }
                    LinkCreditCell(name: "TomerGamerTV", description: "arm64e.x1 PAC/wide-VA IPC fixes, CpuDatap validation and shared-cache slide translation", url: "https://github.com/TomerGamerTV") {
                        LinkCreditIcon(url: "https://github.com/TomerGamerTV.png")
                    }
                    LinkCreditCell(name: "ossieandco", description: "arm64e.x1 support, shared-page target copy and RemoteCall thread-exit safety", url: "https://github.com/ossieandco") {
                        LinkCreditIcon(url: "https://github.com/ossieandco.png")
                    }
                    LinkCreditCell(name: "Ammarrrrrrr", description: "M1 iPad (iPad13,4 / iPadOS 27.0.1 24A446) port: wide-VA pointer canonicalization, aperture normalization, RemoteCall and lifecycle recovery", url: "https://github.com/Ammarrrrrrr") {
                        LinkCreditIcon(url: "https://github.com/Ammarrrrrrr.png")
                    }
                    LinkCreditCell(name: "Chromitsune", description: "iOS 26/27 offsets defaults and iPhone18,3 / 24B156 p_comm offset correction", url: "https://github.com/Chromitsune") {
                        LinkCreditIcon(url: "https://github.com/Chromitsune.png")
                    }
                    LinkCreditCell(name: "Furiri443", description: "A14/39-bit clone rotation, PTOV cache, VFS growth and multi-session log history", url: "https://github.com/Furiri443") {
                        LinkCreditIcon(url: "https://github.com/Furiri443.png")
                    }
                    LinkCreditCell(name: "cool3401", description: "iPad 9 / A13 kread retries and OTA launchd RemoteCall fallback", url: "https://github.com/cool3401") {
                        LinkCreditIcon(url: "https://github.com/cool3401.png")
                    }
                    LinkCreditCell(name: "lxreeeeeeeeenz", description: "Bounded MTE resume retry and RemoteCall shmem LRU work", url: "https://github.com/lxreeeeeeeeenz") {
                        LinkCreditIcon(url: "https://github.com/lxreeeeeeeeenz.png")
                    }
                    LinkCreditCell(name: "remontsuri", description: "RemoteCall shmem page cache LRU eviction", url: "https://github.com/remontsuri") {
                        LinkCreditIcon(url: "https://github.com/remontsuri.png")
                    }
                    LinkCreditCell(name: "da-vinci-noob", description: "RemoteCall call serialization and iOS 27 tweak hardening work", url: "https://github.com/da-vinci-noob") {
                        LinkCreditIcon(url: "https://github.com/da-vinci-noob.png")
                    }
                    LinkCreditCell(name: "IPPYZ", description: "HomePreview Swift 6.2 type-check fixes and MarketplaceEnabler port", url: "https://github.com/IPPYZ") {
                        LinkCreditIcon(url: "https://github.com/IPPYZ.png")
                    }
                    LinkCreditCell(name: "ichitaso", description: "MarketplaceEnabler (khanhduytran0/aintuitweaks) original marketplace eligibility and region-spoof logic", url: "https://github.com/ichitaso/MarketplaceEnabler") {
                        LinkCreditIcon(url: "https://github.com/ichitaso.png")
                    }
                    LinkCreditCell(name: "aidasjurk", description: "HomePreview type-check split for Xcode 26", url: "https://github.com/aidasjurk") {
                        LinkCreditIcon(url: "https://github.com/aidasjurk.png")
                    }
                    LinkCreditCell(name: "CHAMALY", description: "Signed-profile rejection reason in UI/log and libkrw template-family fallback fix", url: "https://github.com/CHAMALY") {
                        LinkCreditIcon(url: "https://github.com/CHAMALY.png")
                    }
                    LinkCreditCell(name: "RyoKamui", description: "APFS parent-namecache path resolution and Diagnostic Reports cleaner", url: "https://github.com/RyoKamui") {
                        LinkCreditIcon(url: "https://github.com/RyoKamui.png")
                    }
                    LinkCreditCell(name: "jacobyz211", description: "Pullover Lite floating app host, App Switcher controller refresh, iOS 27 Dock hide and Cyanide Beta 6 tweak fixes", url: "https://github.com/jacobyz211") {
                        LinkCreditIcon(url: "https://github.com/jacobyz211.png")
                    }
                    LinkCreditCell(name: "cudatuda", description: "APFS immutable/internal flag clearing for 3 App Bypass", url: "https://github.com/cudatuda") {
                        LinkCreditIcon(url: "https://github.com/cudatuda.png")
                    }
                    LinkCreditCell(name: "0xjf", description: "Powercuff and SBCustomizer", url: "https://github.com/zeroxjf") {
                        LinkCreditIcon(url: "https://github.com/zeroxjf.png")
                    }
                    LinkCreditCell(name: "Scream", description: "Hide Icon Labels fix", url: "https://github.com/Scr-eam") {
                        LinkCreditIcon(url: "https://github.com/Scr-eam.png")
                    }
                    LinkCreditCell(name: "drkm9743", description: "Card Overwrite inspiration", url: "https://github.com/drkm9743") {
                        LinkCreditIcon(url: "https://github.com/drkm9743.png")
                    }
                    LinkCreditCell(name: "Yupa", description: "Original SystemColors Patcher", url: "https://github.com/yupa-tt") {
                        LinkCreditIcon(url: "https://github.com/yupa-tt.png")
                    }
                    LinkCreditCell(name: "ShintoKosei", description: "App Decrypt streaming ZIP64 / large-app OOM and Mach port fixes (PR #328)", url: "https://github.com/ShintoKosei") {
                        LinkCreditIcon(url: "https://github.com/ShintoKosei.png")
                    }
                    LinkCreditCell(name: "kesierzg", description: "SystemColor light/dark themes, JIT attach fix and A18 exploit tunable (PR #332)", url: "https://github.com/kesierzg") {
                        LinkCreditIcon(url: "https://github.com/kesierzg.png")
                    }
                }.laraCardRow()
                Section(header: HeaderLabel(text: "Base project & upstream credits", icon: "heart.fill")) {
                LinkCreditCell(name: "Ping-2o", description: "lara-f2 upstream — base project for Better lara-f2", url: "https://github.com/Ping-2o") {
                    LinkCreditIcon(url: "https://github.com/Ping-2o.png")
                }
                LinkCreditCell(name: "roooot", description: "Main Developer", url: "https://github.com/rooootdev") {
                    LinkCreditIcon(url: "https://github.com/rooootdev.png")
                }
                LinkCreditCell(name: "wh1te4ever", description: "Made the kernel-exploit helper", url: "https://github.com/wh1te4ever") {
                    LinkCreditIcon(url: "https://github.com/wh1te4ever.png")
                }
                LinkCreditCell(name: "Duy Tran", description: "Various remotecall-related improvements and features", url: "https://github.com/khanhduytran0") {
                    LinkCreditIcon(url: "https://github.com/khanhduytran0.png")
                }
                LinkCreditCell(name: "AppInstalleriOS", description: "Helped me with offsets and lots of other stuff", url: "https://github.com/AppInstalleriOSGH") {
                    LinkCreditIcon(url: "https://github.com/AppInstalleriOSGH.png")
                }
                LinkCreditCell(name: "jailbreak.party", description: "dirtyZero Tweaks", url: "https://github.com/jailbreakdotparty") {
                    LinkCreditIcon(url: "https://github.com/jailbreakdotparty.png")
                }
                LinkCreditCell(name: "lunginspector", description: "Frontend rewrite", url: "https://github.com/lunginspector") {
                    LinkCreditIcon(url: "https://github.com/lunginspector.png")
                }
                LinkCreditCell(name: "Jurre", description: "EditorView, PocketPoster Helper, various improvements", url: "https://github.com/jurre111") {
                    LinkCreditIcon(url: "https://github.com/jurre111.png")
                }
                LinkCreditCell(name: "neon", description: "Respring Script, zipmgr, fixing Passcode Themes, and adding App Decryption", url: "https://github.com/neonmodder123") {
                    LinkCreditIcon(url: "https://github.com/neonmodder123.png")
                }
                LinkCreditCell(name: "Skadz", description: "Respring Method", url: "https://github.com/skadz108") {
                    LinkCreditIcon(url: "https://github.com/skadz108.png")
                }
                LinkCreditCell(name: "hxhlb", description: "Various bug fixes; iPad Dock (Cyanide port)", url: "https://github.com/hxhlb") {
                    LinkCreditIcon(url: "https://github.com/hxhlb.png")
                }
                LinkCreditCell(name: "leminlimez", description: "Various Cowabunga Tweaks", url: "https://github.com/leminlimez") {
                    LinkCreditIcon(url: "https://github.com/leminlimez.png")
                }
                LinkCreditCell(name: "kolbicz", description: "Cyanide tweak ports (AGPL-3.0)", url: "https://github.com/kolbicz/Cyanide") {
                    LinkCreditIcon(url: "https://github.com/kolbicz.png")
                }
                LinkCreditCell(name: "d1y", description: "cyanide-ios adaptations (StatBar, NSBar, NiceBar, SnowBoard, LiveWP)", url: "https://github.com/d1y/cyanide-ios") {
                    LinkCreditIcon(url: "https://github.com/d1y.png")
                }
                LinkCreditCell(name: "opa334", description: "ChOma/XPF and upstream kernel research (Cyanide/Terminus credits)", url: "https://github.com/opa334") {
                    LinkCreditIcon(url: "https://github.com/opa334.png")
                }
                LinkCreditCell(name: "tomt000", description: "Dynamic Stage inspiration for Dynamic Stage Lite", url: "https://github.com/tomt000") {
                    LinkCreditIcon(url: "https://github.com/tomt000.png")
                }
                LinkCreditCell(name: "rpetrich", description: "Powercuff", url: "https://github.com/rpetrich/Powercuff") {
                    LinkCreditIcon(url: "https://github.com/rpetrich.png")
                }
                LinkCreditCell(name: "Julio Verne", description: "Gravity (Gravity Lite port)", url: "https://github.com/julioverne/Gravity") {
                    LinkCreditIcon(url: "https://github.com/julioverne.png")
                }
                LinkCreditCell(name: "RomashkaTea", description: "Fluidity animation speed tweak (GPL-3.0)", url: "https://github.com/RomashkaTea/Fluidity") {
                    LinkCreditIcon(url: "https://github.com/RomashkaTea.png")
                }
                LinkCreditCell(name: "Ryan Nair (ryannair05)", description: "Cylinder-Reborn maintainer (MIT)", url: "https://github.com/ryannair05/Cylinder-Reborn") {
                    LinkCreditIcon(url: "https://github.com/ryannair05.png")
                }
                LinkCreditCell(name: "Reed Weichler (rweichler)", description: "Original Cylinder author (MIT)", url: "https://github.com/rweichler") {
                    LinkCreditIcon(url: "https://github.com/rweichler.png")
                }
                LinkCreditCell(name: "Beta382", description: "Cylinder-Reborn Lua effects contributor", url: "https://github.com/Beta382") {
                    LinkCreditIcon(url: "https://github.com/Beta382.png")
                }
                LinkCreditCell(name: "JGTweaks", description: "Cylinder-Reborn Lua effects contributor", url: "https://github.com/JGTweaks") {
                    LinkCreditIcon(url: "https://github.com/JGTweaks.png")
                }
                LinkCreditCell(name: "KnifeOfPi", description: "Cylinder-Reborn Lua effects contributor", url: "https://github.com/KnifeOfPi") {
                    LinkCreditIcon(url: "https://github.com/KnifeOfPi.png")
                }
                LinkCreditCell(name: "Qaanol", description: "Cylinder-Reborn Lua effects contributor", url: "https://github.com/Qaanol") {
                    LinkCreditIcon(url: "https://github.com/Qaanol.png")
                }
                LinkCreditCell(name: "ViktorX11", description: "Cylinder-Reborn Lua effects contributor", url: "https://github.com/ViktorX11") {
                    LinkCreditIcon(url: "https://github.com/ViktorX11.png")
                }
                LinkCreditCell(name: "cylgom", description: "Cylinder-Reborn Lua effects contributor", url: "https://github.com/cylgom") {
                    LinkCreditIcon(url: "https://github.com/cylgom.png")
                }
                LinkCreditCell(name: "gertab", description: "Cylinder-Reborn Lua effects contributor", url: "https://github.com/gertab") {
                    LinkCreditIcon(url: "https://github.com/gertab.png")
                }
                LinkCreditCell(name: "r_idn", description: "Cylinder-Reborn Lua effects contributor", url: "https://github.com/r-idn") {
                    LinkCreditIcon(url: "https://github.com/r-idn.png")
                }
                LinkCreditCell(name: "supermamon", description: "Cylinder-Reborn Lua effects contributor", url: "https://github.com/supermamon") {
                    LinkCreditIcon(url: "https://github.com/supermamon.png")
                }
                LinkCreditCell(name: "Lua", description: "Lua 5.5.1 embedded runtime (MIT)", url: "https://www.lua.org") {
                    LinkCreditIcon(url: "https://github.com/lua.png")
                }
                LinkCreditCell(name: "0xjohnny", description: "Terminus (Revealer team) ANE exploit and carriers — GPL-3.0", url: "https://github.com/0xjohnny") {
                    LinkCreditIcon(url: "https://github.com/0xjohnny.png")
                }
                LinkCreditCell(name: "ecc521", description: "Terminus freed-page KASLR slide resolver", url: "https://github.com/ecc521") {
                    LinkCreditIcon(url: "https://github.com/ecc521.png")
                }
                LinkCreditCell(name: "forcequit", description: "Terminus RemoteCall work", url: "https://github.com/forcequitOS") {
                    LinkCreditIcon(url: "https://github.com/forcequitOS.png")
                }
                LinkCreditCell(name: "htrowii", description: "Terminus ANE research", url: "https://github.com/htrowii") {
                    LinkCreditIcon(url: "https://github.com/htrowii.png")
                }
                LinkCreditCell(name: "weezerOSINT", description: "Terminus team effort and Zword tooling", url: "https://github.com/weezerOSINT") {
                    LinkCreditIcon(url: "https://github.com/weezerOSINT.png")
                }
                LinkCreditCell(name: "Zword", description: "Reverse-engineering tooling (Terminus credits)", url: "https://github.com/sai2fast/zword") {
                    LinkCreditIcon(url: "https://github.com/sai2fast.png")
                }
                LinkCreditCell(name: "kolbicz", description: "Cyanide-terminus Beta 5 preview — Terminus core integration, 42-bit MTE/socket/RemoteCall fixes (AGPL-3.0)", url: "https://github.com/kolbicz/Cyanide-terminus") {
                    LinkCreditIcon(url: "https://github.com/kolbicz.png")
                }
                LinkCreditCell(name: "Alfie CG", description: "libgrabkernel2 (Terminus/Cyanide credits)", url: "https://github.com/alfiecg24") {
                    LinkCreditIcon(url: "https://github.com/alfiecg24.png")
                }
                LinkCreditCell(name: "Siguza", description: "libkrw (Terminus credits)", url: "https://github.com/Siguza") {
                    LinkCreditIcon(url: "https://github.com/Siguza.png")
                }
                }.laraCardRow()
                Section(header: HeaderLabel(text: "License notices", icon: "doc.text")) {
                    Text("Better lara-f2 is distributed under GNU AGPL-3.0, based on Ping-2o/lara-f2 (upstream). Larp-iOS customization, Saved Tweaks profile, Russian localization and runtime tuning are adapted from Lumid-Off/Larp-iOS (AGPL-3.0; credits Lumid-Off, rodrise1337, Mak5er); FlexClock artwork is credited to tr3tol (see fc_source_LICENSE.txt / fc_artwork_NOTICE.txt). Ported Cyanide feature logic/UI is AGPL-3.0 (kolbicz/Cyanide). Ported Fluidity animation-speed logic/UI is GPL-3.0 (RomashkaTea/Fluidity), based on Terminus (0xjohnny, ecc521, forcequit, htrowii, weezerOSINT, Zword, Alfie CG, opa334, wh1te4ever, Siguza as applicable). Cylinder-Reborn and original Cylinder logic, bundled Lua effect scripts, and UI are MIT (Copyright (c) 2014 Reed Weichler; Copyright (c) 2021-2026 Ryan Nair), with script credits to Beta382, JGTweaks, KnifeOfPi, Qaanol, ViktorX11, cylgom, gertab, r_idn, rweichler and supermamon. Embedded Lua 5.5.1 is Copyright (c) 1994-2026 Lua.org, PUC-Rio, MIT. Terminus (0xjohnny and contributors) ANE transport/templates and profile-invariant work are GPL-3.0; Terminus-derived files are marked in NOTICE_Terminus.txt with the full GPL-3.0 text in LICENSE_Terminus_GPL-3.0.txt. Full license texts are bundled in the app and repository (LICENSE, LICENSE_Cyanide_*.txt, LICENSE_Fluidity_GPL-3.0.txt, LICENSE_Cylinder_MIT.txt, LICENSE_Lua_MIT.txt, NOTICE_Cylinder.txt, LICENSE_Terminus_GPL-3.0.txt, NOTICE_Terminus.txt).")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }.laraCardRow()
            }
        .laraScreen()
        .navigationTitle("Credits")
    }
}
