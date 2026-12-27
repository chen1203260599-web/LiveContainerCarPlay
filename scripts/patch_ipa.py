#!/usr/bin/env python3
import os, sys, shutil, zipfile, plistlib, tempfile
from pathlib import Path
import lief

ROOT = Path(__file__).resolve().parent.parent
IPA = ROOT / 'LiveContainer_Decrypted.ipa'
DYLIB = ROOT / 'LCCarPlay.dylib'
OUT_IPA = ROOT / 'LiveContainer_CarPlay.ipa'
WORK = Path('/tmp/lc_carplay_build')
APP = WORK / 'Payload' / 'LiveContainer.app'

def main():
    if WORK.exists():
        shutil.rmtree(WORK)
    WORK.mkdir(parents=True)
    with zipfile.ZipFile(IPA) as z:
        z.extractall(WORK)
    exe = APP / APP.joinpath('Info.plist') and APP / plistlib.load(open(APP / 'Info.plist', 'rb'))['CFBundleExecutable']
    if not exe.exists():
        raise SystemExit(f'missing executable {exe}')

    # 1. copy dylib into Frameworks
    fw = APP / 'Frameworks'
    fw.mkdir(exist_ok=True)
    shutil.copy2(DYLIB, fw / 'LCCarPlay.dylib')

    # 2. inject LC_LOAD_DYLIB into main executable
    fat = lief.MachO.parse(str(exe))
    binary = fat.at(0) if hasattr(fat, 'at') else fat[0]
    if not any('LCCarPlay.dylib' in getattr(lib, 'name', '') for lib in binary.libraries):
        binary.add_library('@executable_path/Frameworks/LCCarPlay.dylib')
        print('injected @executable_path/Frameworks/LCCarPlay.dylib')
    else:
        print('dylib already injected')
    if binary.has_code_signature:
        try:
            binary.remove(binary.code_signature)
        except Exception as e:
            print('remove signature warning:', e)
    binary.write(str(exe))

    # 3. patch Info.plist
    info_path = APP / 'Info.plist'
    with open(info_path, 'rb') as f:
        info = plistlib.load(f)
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
    info['LSApplicationCategoryType'] = 'public.app-category.navigation'
    info['CFBundleVersion'] = '3801'
    with open(info_path, 'wb') as f:
        plistlib.dump(info, f, sort_keys=False)
    print('patched Info.plist:', manifest)

    # 4. repack
    if OUT_IPA.exists():
        OUT_IPA.unlink()
    with zipfile.ZipFile(OUT_IPA, 'w', zipfile.ZIP_DEFLATED) as z:
        for p in (WORK / 'Payload').rglob('*'):
            if p.is_file():
                z.write(p, p.relative_to(WORK))
    print('created', OUT_IPA, OUT_IPA.stat().st_size)

if __name__ == '__main__':
    main()
