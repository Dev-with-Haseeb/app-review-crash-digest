import 'models.dart';

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

const _severityColor = {
  'critical': '#B42318',
  'high': '#DC6803',
  'medium': '#B54708',
  'low': '#027A48',
};

/// Clean, email-ready daily report. Inline CSS only, royal-blue brand
/// (#0A5CB2) to match the owner's profile. No external assets, no scripts.
String renderReportHtml(Digest d) {
  final date = d.reportDate.toIso8601String().substring(0, 10);
  final top3 = d.issues.take(3).toList();
  final rest = d.issues.skip(3).toList();
  final info = d.dataSource;

  final String banner;
  if (d.demoData) {
    banner =
        '<div style="margin-bottom:16px;padding:10px 12px;background:#FFFAEB;border:1px solid #FEDF89;border-radius:8px;font-size:12.5px;color:#93370D"><strong>Demo data:</strong> fictional app with invented reviews and crashes, built to show the system end to end. A client version reads your real store reviews and crash reports.</div>';
  } else {
    final store = info.store ?? 'the app store';
    final country =
        info.country == null ? '' : ' (${info.country!.toUpperCase()})';
    final fetched = info.fetchedAt == null
        ? ''
        : ', fetched ${info.fetchedAt!.toIso8601String().substring(0, 10)}';
    banner =
        '<div style="margin-bottom:16px;padding:10px 12px;background:#ECFDF3;border:1px solid #ABEFC6;border-radius:8px;font-size:12.5px;color:#05603A"><strong>Real public reviews from ${_esc(store)}$country$fetched.</strong> Crash data is not public — connect Crashlytics/Play Console in a client version.</div>';
  }

  final distribution = [
    for (var star = 1; star <= 5; star++)
      '$star/5: ${d.ratingDistribution[star] ?? 0}',
  ].join(' · ');

  String issueRow(IssueGroup i, int rank) {
    final color = _severityColor[i.severity] ?? '#344054';
    return '''
    <tr>
      <td style="padding:14px 16px;border-bottom:1px solid #EAECF0;vertical-align:top">
        <div style="font-size:15px;font-weight:700;color:#101828">
          $rank. ${_esc(i.title)}
          <span style="display:inline-block;margin-left:8px;padding:2px 8px;border-radius:999px;background:${color}1A;color:$color;font-size:11px;font-weight:700;text-transform:uppercase;letter-spacing:.04em">${i.severity}</span>
        </div>
        <div style="margin-top:4px;font-size:13px;color:#475467">
          ${i.reviewCount} reviews${i.crashEvents > 0 ? ' · ${i.crashEvents} crash events' : ''}
          · ${i.platforms.join(' + ')}${i.firstSeenVersion.isNotEmpty ? ' · since v${_esc(i.firstSeenVersion)}' : ''}
        </div>
        ${i.exampleQuote.isEmpty ? '' : '<div style="margin-top:8px;padding:10px 12px;background:#F8FAFC;border-left:3px solid #0A5CB2;border-radius:6px;font-size:13px;color:#344054;font-style:italic">${_esc(i.exampleQuote)}</div>'}
        <div style="margin-top:8px;font-size:13px;color:#101828"><strong>Fix:</strong> ${_esc(i.suggestedAction)}</div>
      </td>
    </tr>''';
  }

  String statCell(String value, String label) => '''
    <td style="padding:12px 8px;text-align:center;background:#F0F6FD;border-radius:10px">
      <div style="font-size:22px;font-weight:800;color:#0A5CB2">$value</div>
      <div style="font-size:11px;color:#475467;text-transform:uppercase;letter-spacing:.05em">$label</div>
    </td>''';

  return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Daily App Digest — ${_esc(d.appName)} — $date</title></head>
<body style="margin:0;padding:24px 12px;background:#EEF2F7;font-family:-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif">
<div style="max-width:680px;margin:0 auto;background:#FFFFFF;border-radius:16px;overflow:hidden;box-shadow:0 4px 24px rgba(16,24,40,.10)">
  <div style="background:linear-gradient(90deg,#0A5CB2,#034795);padding:26px 28px;color:#FFFFFF">
    <div style="font-size:12px;font-weight:700;letter-spacing:.12em;text-transform:uppercase;opacity:.85">Daily App Digest · $date</div>
    <div style="margin-top:6px;font-size:24px;font-weight:800;line-height:1.25">${_esc(d.appName)}</div>
    <div style="margin-top:8px;font-size:15px;line-height:1.5;opacity:.95">${_esc(d.headline)}</div>
    <div style="margin-top:8px;font-size:12px;opacity:.8">${_esc(d.summarizerLabel)} · ${d.demoData ? 'Demo data' : 'Real public reviews'}</div>
  </div>
  <div style="padding:22px 28px">
    $banner
    <p style="margin:0 0 18px;font-size:14.5px;line-height:1.6;color:#344054">${_esc(d.summary)}</p>
    <table role="presentation" width="100%" cellspacing="6" cellpadding="0"><tr>
      ${statCell('${d.newReviews}', 'new reviews')}
      ${d.demoData ? statCell('${d.newCrashEvents}', 'new crash events') : statCell('${d.totalReviews}', 'total reviews')}
      ${statCell('${d.averageRating.toStringAsFixed(1)}/5', 'average rating')}
      ${statCell('${d.urgentFlags.length}', 'urgent flags')}
    </tr></table>
    <div style="margin:6px 0 0;font-size:12.5px;color:#667085">Rating trend: ${_esc(d.ratingTrend)} · ${d.demoData ? '${d.totalReviews} reviews and ${d.totalCrashEvents} crash events analysed in total.' : '${d.totalReviews} reviews analysed in total.'}</div>
    <div style="margin:4px 0 0;font-size:12.5px;color:#667085">Rating distribution: $distribution</div>

    ${d.urgentFlags.isEmpty ? '' : '''
    <div style="margin-top:20px;padding:14px 16px;background:#FEF3F2;border:1px solid #FECDCA;border-radius:10px">
      <div style="font-size:13px;font-weight:800;color:#B42318;text-transform:uppercase;letter-spacing:.05em">⚠ Needs attention today</div>
      ${d.urgentFlags.map((f) => '<div style="margin-top:6px;font-size:13.5px;color:#7A271A">${_esc(f)}</div>').join()}
    </div>'''}

    <h2 style="margin:26px 0 4px;font-size:17px;color:#101828">Top issues to fix first</h2>
    <table role="presentation" width="100%" cellspacing="0" cellpadding="0">
      ${top3.asMap().entries.map((e) => issueRow(e.value, e.key + 1)).join()}
    </table>

    ${rest.isEmpty ? '' : '''
    <h2 style="margin:26px 0 4px;font-size:17px;color:#101828">Also on the radar</h2>
    <table role="presentation" width="100%" cellspacing="0" cellpadding="0">
      ${rest.asMap().entries.map((e) => issueRow(e.value, e.key + 4)).join()}
    </table>'''}

    <h2 style="margin:26px 0 8px;font-size:17px;color:#101828">Suggested fix order</h2>
    <ol style="margin:0;padding-left:20px;font-size:14px;line-height:1.9;color:#344054">
      ${d.fixOrder.map((f) => '<li>${_esc(f)}</li>').join()}
    </ol>

    <div style="margin-top:28px;padding-top:16px;border-top:1px solid #EAECF0;font-size:12px;color:#98A2B3;line-height:1.6">
      Generated by App Review &amp; Crash Digest — custom Dart backend · ${_esc(d.summarizerLabel)}.
      Built by Haseeb Ahmed (Flutter developer, Rawalpindi UTC+5) with AI assistance.
      Want this running on your app's real reviews? Reply and ask for the paid-trial version.
    </div>
  </div>
</div>
</body></html>''';
}
