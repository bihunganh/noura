"""Inspect an already-built offline diagnostic APK. Never invokes adb/devices/install.
Uses only existing build-tools; does not download tools or mutate Android SDK.
"""
import argparse
from pathlib import Path
import re
import subprocess
import zipfile

import r0_runner as c

TOOLS=Path('C:/Android/Sdk/build-tools/36.0.0')
PACKAGE='com.example.noura.progressm3diag'

def parse(badging,manifest,signature):
    c.require("package: name='"+PACKAGE+"' versionCode='5001'" in badging,'APK_ID_VERSION')
    c.require("launchable-activity: name='com.example.noura.ProgressDiagActivity'" in badging,'APK_LAUNCHER')
    c.require('com.example.noura.MainActivity' not in manifest,'MAIN_ACTIVITY_PRESENT')
    c.require('android.permission.INTERNET' not in manifest and 'android.permission.INTERNET' not in badging,'INTERNET_PRESENT')
    c.require(re.search(r'android:allowBackup[^\n]*(?:=false\b|0x0\b)',manifest) is not None,'BACKUP')
    c.require(re.search(r'android:debuggable[^\n]*(0xffffffff|true)',manifest) is not None,'NOT_DEBUGGABLE')
    c.require('dataExtractionRules' in manifest,'TRANSFER_RULES')
    c.require('Verifies' in signature,'SIGNATURE')
    return {'package':PACKAGE,'version_code':5001,'launcher':'com.example.noura.ProgressDiagActivity',
      'internet_permission':False,'allow_backup':False,'debuggable':True,'signature_verified':True,
      'install_run_approved':False,'target':None,'NP_runtime_cases':{f'NP{i:02}':'NOT_RUN' for i in range(1,9)}}

def inspect(apk,output):
    path=Path(apk).resolve()
    c.require(path.is_file() and path.suffix=='.apk','APK_FILE')
    def run(cmd):
        p=subprocess.run(cmd,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=90)
        c.require(p.returncode==0,'APK_TOOL_FAILED')
        return p.stdout.decode('utf-8',errors='replace')
    badging=run([str(TOOLS/'aapt2.exe'),'dump','badging',str(path)])
    manifest=run([str(TOOLS/'aapt2.exe'),'dump','xmltree',str(path),'--file','AndroidManifest.xml'])
    signature=run([str(TOOLS/'apksigner.bat'),'verify','--verbose',str(path)])
    value=parse(badging,manifest,signature)
    rules=run([str(TOOLS/'aapt2.exe'),'dump','xmltree',str(path),'--file','res/xml/food_dev_data_extraction_rules.xml'])
    c.require('E: cloud-backup' in rules and 'E: device-transfer' in rules and
      rules.count('E: exclude')==10 and 'E: include' not in rules,'TRANSFER_EXCLUSIONS')
    with zipfile.ZipFile(path) as archive:
        c.require(not any(n.endswith('config/dev.json') or n.endswith('.env') for n in archive.namelist()),'CONFIG_IN_APK')
    value.update({'apk':str(path),'apk_sha256':c.sha(path),'size_bytes':path.stat().st_size,
      'tools_sha256':{n:c.sha(TOOLS/n) for n in ('aapt2.exe','apksigner.bat','lib/apksigner.jar')},
      'inspection_kind':'OFFLINE_COMPILED_APK_NOT_NATIVE_RUNTIME'})
    out=Path(output)
    c.write_new(out,value)
    for name,text in [('badging',badging),('manifest',manifest),('signature',signature),('rules',rules)]:
        with out.with_suffix('.'+name+'.txt').open('x',encoding='utf-8') as h:h.write(text)
    return value

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--apk',required=True);p.add_argument('--output',required=True)
    a=p.parse_args()
    try:
        inspect(a.apk,a.output);print('PASS_OFFLINE_APK_INSPECTION_NOT_RUNTIME')
    except Exception:
        print('APK_INSPECTION_STOP_REDACTED');raise SystemExit(2)
