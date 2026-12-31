import ssl
import sys


def element(data, offset):
    length = data[offset + 1]
    start = offset + 2
    if length & 0x80:
        size = length & 0x7F
        length = int.from_bytes(data[start:start + size], "big")
        start += size
    return start, start + length


def subject_range(der):
    certificate, _ = element(der, 0)
    cursor, _ = element(der, certificate)
    if der[cursor] == 0xA0:
        cursor = element(der, cursor)[1]
    for _ in ("serial", "signature", "issuer", "validity"):
        cursor = element(der, cursor)[1]
    return cursor, element(der, cursor)[1]


def main():
    with open(sys.argv[1]) as source:
        der = ssl.PEM_cert_to_DER_cert(source.read())
    begin, end = subject_range(der)
    print("namespace mh::net {")
    print("const u8 kRootCertificateData[] = { %s };" % ", ".join(map(str, der)))
    print("const RootCertificate kRootCertificates[] = { { 0, 0, %d, %d, %d } };" % (len(der), begin, end - begin))
    print("const usize kRootCertificateCount = 1;")
    print("}")


main()
