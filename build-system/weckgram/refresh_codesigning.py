"""Copy build-system/fake-codesigning with provisioning profiles that have not expired.

The repository's stand-in profiles expired on 2026-10-30, and rules_apple refuses an expired profile. Each one is
signed again, with a new date, by the self-signed certificate that lies next to it. A device accepts neither the
original nor the copy: the IPA is re-signed when it is installed.
"""
import datetime
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile


def openssl(*arguments, data=None):
    return subprocess.run(['openssl', *arguments], input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True).stdout


def read_p12(path):
    arguments = ['pkcs12', '-in', path, '-passin', 'pass:', '-nodes']
    try:
        # OpenSSL 3 reads the old encryption of this file only with -legacy, which LibreSSL does not know.
        return openssl(*arguments, '-legacy')
    except subprocess.CalledProcessError:
        return openssl(*arguments)


def main(source, destination):
    shutil.copytree(source, destination)
    profiles = os.path.join(destination, 'profiles')
    now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None, microsecond=0)

    with tempfile.TemporaryDirectory() as temporary:
        identity = os.path.join(temporary, 'identity.pem')
        with open(identity, 'wb') as file:
            file.write(read_p12(os.path.join(source, 'certs', 'SelfSigned.p12')))
        certificate = openssl('x509', '-in', identity, '-outform', 'der')

        for name in sorted(os.listdir(profiles)):
            if not name.endswith('.mobileprovision'):
                continue
            path = os.path.join(profiles, name)
            profile = plistlib.loads(openssl('smime', '-inform', 'der', '-verify', '-noverify', '-in', path))
            profile['CreationDate'] = now
            profile['ExpirationDate'] = now + datetime.timedelta(days=365)
            profile['DeveloperCertificates'] = [certificate]
            profile.pop('DER-Encoded-Profile', None)
            signed = openssl('smime', '-sign', '-binary', '-nodetach', '-outform', 'der', '-md', 'sha256', '-signer', identity, '-inkey', identity, data=plistlib.dumps(profile))
            with open(path, 'wb') as file:
                file.write(signed)
            print('{}: valid until {}'.format(name, profile['ExpirationDate']))


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit('usage: refresh_codesigning.py <source directory> <new directory>')
    main(sys.argv[1], sys.argv[2])
