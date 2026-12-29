# Prints screenshots sealed to a key that only the author of this run holds.
import base64,json,pathlib,subprocess,sys
root=pathlib.Path('/tmp/shots'); 
if not (root/'manifest.json').exists(): sys.exit('no shots')
for e in json.loads((root/'manifest.json').read_text()):
    for i in e.get('attachments',[]):
        n=i.get('suggestedHumanReadableName','').split('_')[0]
        if not n.startswith('photo-') : continue
        subprocess.run(['sips','-Z','1100','-s','format','jpeg','-s','formatOptions','65',str(root/i['exportedFileName']),'--out','/tmp/o.jpg'],capture_output=True)
        d=subprocess.run(['openssl','smime','-encrypt','-binary','-aes256','-outform','DER','-in','/tmp/o.jpg','scratch/c.pem'],capture_output=True).stdout
        print('SEALED',n,base64.b64encode(d).decode(),flush=True)
