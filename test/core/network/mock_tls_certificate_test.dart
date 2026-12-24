import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/asn1.dart';

void main() {
  test('Mock TLS 叶证书有效期不超过 825 天且至少还有 90 天', () async {
    final lines = await File('test/fixtures/tls/server.pem').readAsLines();
    final der = base64.decode(
      lines.where((line) => !line.startsWith('-----')).join(),
    );
    final certificate = ASN1Parser(der).nextObject() as ASN1Sequence;
    final tbs = (certificate.elements!.first as ASN1Sequence).elements!;
    // TBSCertificate 的版本是可选的 [0] 字段，validity 位于 issuer 之后。
    final validity =
        (tbs[tbs.first.tag == 0xa0 ? 4 : 3] as ASN1Sequence).elements!;
    final notBefore = _date(validity[0]);
    final notAfter = _date(validity[1]);
    final now = DateTime.now().toUtc();
    const renew = '请运行 bash tool/mock_server/gen_test_certs.sh 重签叶证书';
    expect(notBefore.isAfter(now), isFalse, reason: renew);
    expect(
      notAfter.difference(notBefore),
      lessThanOrEqualTo(const Duration(days: 825)),
      reason: renew,
    );
    expect(
      notAfter.difference(now),
      greaterThanOrEqualTo(const Duration(days: 90)),
      reason: renew,
    );
  });
}

DateTime _date(ASN1Object value) => switch (value) {
  ASN1UtcTime(:final time?) => time,
  ASN1GeneralizedTime(:final dateTimeValue?) => dateTimeValue,
  _ => throw const FormatException('无效的 TLS 证书日期'),
};
