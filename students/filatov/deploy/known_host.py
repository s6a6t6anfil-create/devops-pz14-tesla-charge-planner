"""Extract a host public key only from authenticated GetConsoleOutput for this EC2."""
import base64, hashlib, ipaddress, json, os, re, struct, sys
def extract(payload, expected_instance, ip, scanned="", existing_pin=""):
    if payload.get('InstanceId') != expected_instance:
        raise ValueError('Wrong EC2 identity in console response')
    if not ipaddress.IPv4Address(ip).is_global:
        raise ValueError('Expected a public IPv4')
    text = payload.get('Output') or ''
    if 'OPTIMA_PZ14_HOSTKEY ' not in text and 'ssh_host_ed25519_key.pub' not in text:
        try: text = base64.b64decode(text, validate=True).decode()
        except (ValueError, UnicodeError): pass
    keys = set(re.findall(r'^OPTIMA_PZ14_HOSTKEY (ssh-ed25519 [A-Za-z0-9+/=]+)(?:\s|$)', text, re.M))
    if not keys and scanned:
        fingerprints = set(re.findall(
            r'ssh_host_ed25519_key\.pub\s*\n[^\n]*The key fingerprint is:\s*\n[^\n]*?(SHA256:[A-Za-z0-9+/]+)',
            text,
        ))
        pin_instance, _, pin = existing_pin.partition(" ")
        if not fingerprints and pin_instance == expected_instance and re.fullmatch(r'SHA256:[A-Za-z0-9+/]{43}', pin):
            fingerprints.add(pin)
        if len(fingerprints) == 1:
            for host, kind, value in re.findall(r'^(\S+) (ssh-ed25519) ([A-Za-z0-9+/=]+)$', scanned, re.M):
                digest = hashlib.sha256(base64.b64decode(value, validate=True)).digest()
                fingerprint = 'SHA256:' + base64.b64encode(digest).decode().rstrip('=')
                if host == ip and fingerprint in fingerprints:
                    keys.add(kind + ' ' + value)
    if len(keys) != 1:
        raise ValueError('Missing or ambiguous console host key')
    key = keys.pop()
    blob = base64.b64decode(key.split()[1], validate=True)
    # SSH public key wire format: length + type + length + 32-byte key.
    kind_len = struct.unpack('>I', blob[:4])[0]
    kind = blob[4:4+kind_len]
    offset = 4+kind_len
    size = struct.unpack('>I', blob[offset:offset+4])[0]
    if kind != b'ssh-ed25519' or size != 32 or len(blob) != offset+4+size:
        raise ValueError('Invalid Ed25519 public key')
    return ip + ' ' + key + '\n'
if __name__ == '__main__':
    try:
        payload=json.load(sys.stdin)
        scanned = open(sys.argv[3], encoding="ascii").read() if len(sys.argv) > 3 else ""
        sys.stdout.write(extract(payload, sys.argv[1], sys.argv[2], scanned, os.getenv("PZ14_EXISTING_HOST_PIN", "")))
    except (ValueError, KeyError, IndexError, OSError, struct.error):
        sys.exit('Verified EC2 console host key unavailable; deployment stopped.')
