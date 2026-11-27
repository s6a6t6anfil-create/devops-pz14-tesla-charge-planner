"""Local fixtures only; no AWS credentials or HTTP calls."""
import base64, hashlib, importlib.util, io, json, os, pathlib, struct, subprocess, unittest
ROOT=pathlib.Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('known_host', ROOT/'deploy/known_host.py')
known=importlib.util.module_from_spec(spec);spec.loader.exec_module(known)
class DeploymentSafety(unittest.TestCase):
    def setUp(self):
        self.instance='i-0123456789abcdef0';self.ip='1.1.1.1'
        self.key='ssh-ed25519 '+base64.b64encode(struct.pack('>I',11)+b'ssh-ed25519'+struct.pack('>I',32)+bytes(range(32))).decode()
        self.text='boot\nOPTIMA_PZ14_HOSTKEY '+self.key+' fixture\n'
    def test_authenticated_console_identity_and_key(self):
        payload={'InstanceId':self.instance,'Output':self.text}
        self.assertEqual(known.extract(payload,self.instance,self.ip),self.ip+' '+self.key+'\n')
        payload['Output']=base64.b64encode(self.text.encode()).decode()
        self.assertEqual(known.extract(payload,self.instance,self.ip),self.ip+' '+self.key+'\n')
        with self.assertRaises(ValueError):known.extract(payload,'i-99999999999999999',self.ip)
    def test_missing_or_malformed_key_fails_closed(self):
        for text in ['', 'OPTIMA_PZ14_HOSTKEY ssh-ed25519 YQ==\n']:
            with self.assertRaises((ValueError,struct.error)):known.extract({'InstanceId':self.instance,'Output':text},self.instance,self.ip)
    def test_scanned_key_requires_matching_console_fingerprint(self):
        value = self.key.split()[1]
        digest = hashlib.sha256(base64.b64decode(value)).digest()
        fp = base64.b64encode(digest).decode().rstrip('=')
        text = ('cloud-init: Your public key has been saved in /etc/ssh/ssh_host_ed25519_key.pub\n'
                'cloud-init: The key fingerprint is:\n'
                f'cloud-init: SHA256:{fp} root@host\n')
        payload = {'InstanceId': self.instance, 'Output': text}
        self.assertEqual(known.extract(payload, self.instance, self.ip, self.ip+' '+self.key), self.ip+' '+self.key+'\n')
        with self.assertRaises(ValueError):
            known.extract(payload, self.instance, self.ip, '8.8.8.8 '+self.key)
    def test_recorded_console_pin_is_bound_to_the_same_instance(self):
        digest = hashlib.sha256(base64.b64decode(self.key.split()[1])).digest()
        pin = self.instance+' SHA256:'+base64.b64encode(digest).decode().rstrip('=')
        payload = {'InstanceId': self.instance, 'Output': 'second boot without keys'}
        self.assertEqual(known.extract(payload, self.instance, self.ip, self.ip+' '+self.key, pin), self.ip+' '+self.key+'\n')
        with self.assertRaises(ValueError):
            known.extract(payload, self.instance, self.ip, self.ip+' '+self.key, pin.replace(self.instance, 'i-99999999999999999'))
    def test_cleanup_rejects_resource_create_or_wrong_delete(self):
        script=ROOT/'deploy/check-close-plan.py'
        for address,actions,expected in [
            ('aws_vpc_security_group_ingress_rule.ssh[0]',['delete'],0),
            ('aws_instance.pz14',['create'],1),
            ('aws_instance.pz14',['delete'],1),
            ('aws_vpc_security_group_ingress_rule.app[0]',['update'],1),
        ]:
            payload={'resource_changes':[{'address':address,'change':{'actions':actions}}]}
            r=subprocess.run(['python3',str(script)],input=json.dumps(payload),capture_output=True,text=True)
            self.assertEqual(r.returncode,expected)
if __name__=='__main__':unittest.main()
