#!/usr/bin/env python3
import os, sys, shutil, zipfile, plistlib, argparse
from pathlib import Path
import lief

ROOT = Path(__file__).resolve().parent.parent
IPA = ROOT / 'LiveContainer_Decrypted.ipa'
DYLIB = ROOT / 'LCCarPlay.dylib'

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--mode', choices=['maps', 'audio'], required=True)
    ap.add_argument('--work', required=True)
    ap.add_argument('--out', required=True)
    args = ap.parse_args()
    WORK = Path(args.work)
    OUT_IPA = Path(args.out)
    if WORK.exists():
        shutil.rmtree(WORK)
    WORK.mkdir(parents=True)
    with zipfile.ZipFile(IPA) as z:
        z.extractall(WORK)
    APP = WORK / 'Payload' / 'LiveContainer.app'
    with open(APP / 'Info.plist', 'rb') as f:
        info = plistlib.load(f)
    exe = APP / info['CFBundleExecutable']
    if not exe.exists():
        raise SystemExit(f'missing executable {exe}')

    fw = APP / 'Frameworks'
    fw.mkdir(exist_ok=True)
    shutil.copy2(DYLIB, fw / 'LCCarPlay.dylib')

    fat = lief.MachO.parse(str(exe))
    binary = fat.at(0) if hasattr(fat, 'at') else fat[0]
    if not any('LCCarPlay.dylib' in getattr(lib, 'name', '') for lib in binary.libraries):
        binary.add_library('@executable_path/Frameworks/LCCarPlay.dylib')
        print('injected @executable_path/Frameworks/LCCarPlay.dylib')
    else:
        print('dylib already injected')
    try:
        cs = binary.code_signature
        if cs:
            binary.remove(cs)
            print('removed old code signature')
    except Exception as e:
        print('remove signature warning:', e)
    binary.write(str(exe))

    info_path = APP / 'Info.plist'
    manifest = info.get('UIApplicationSceneManifest') or {}
    manifest['UIApplicationSupportsMultipleScenes'] = True
    configs = manifest.get('UISceneConfigurations') or {}
    configs['CPTemplateApplicationSceneSessionRoleApplication'] = [{
        'UISceneClassName': 'CPTemplateApplicationScene',
        'UISceneConfigurationName': 'CarPlay',
        'UISceneDelegateClassName': 'LCCarPlaySceneDelegate',
    }]
    manifest['UISceneConfigurations'] = configs
    info['UIApplicationSceneManifest'] = manifest
    info['LSApplicationCategoryType'] = 'public.app-category.music' if args.mode == 'audio' else 'public.app-category.navigation'
    info['LCCarPlayMode'] = args.mode
    info['CFBundleVersion'] = '3801'
    with open(info_path, 'wb') as f:
        plistlib.dump(info, f, sort_keys=False)
    print(f'patched Info.plist mode={args.mode}', manifest)

    if OUT_IPA.exists():
        OUT_IPA.unlink()
    with zipfile.ZipFile(OUT_IPA, 'w', zipfile.ZIP_DEFLATED) as z:
        for p in (WORK / 'Payload').rglob('*'):
            if p.is_file():
                z.write(p, p.relative_to(WORK))
    print('created', OUT_IPA, OUT_IPA.stat().st_size)

if __name__ == '__main__':
    main()
