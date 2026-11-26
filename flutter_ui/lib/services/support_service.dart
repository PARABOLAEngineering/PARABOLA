import '../ffi_bridge.dart';

const String kPatreonDonateUrl = 'https://patreon.com/departmentoftheunseen';
const String kKofiDonateUrl = 'https://ko-fi.com/departmentoftheunseen';
const String kStrikeDonateUrl = 'https://strike.me/@pumpkinhead';
const String kCashAppHandle = r'$horrorpunkwizard';
const String kCashAppDonateUrl = r'https://cash.app/$horrorpunkwizard';
const String kXSocialHandle = '@deptoftheunseen';
const String kXSocialUrl = 'https://x.com/deptoftheunseen';
const String kDefaultDonateUrl = kPatreonDonateUrl;

class SupportLinkOption {
  final String id;
  final String label;
  final String kind; // 'sponsor' | 'social'
  final String handle;
  final String? url;
  final bool comingSoon;

  const SupportLinkOption({
    required this.id,
    required this.label,
    required this.kind,
    required this.handle,
    required this.url,
    this.comingSoon = false,
  });

  factory SupportLinkOption.fromMap(Map<String, dynamic> map) {
    final rawUrl = (map['url'] as String?)?.trim();
    return SupportLinkOption(
      id: (map['id'] as String?) ?? '',
      label: (map['label'] as String?) ?? '',
      kind: (map['kind'] as String?) ?? 'sponsor',
      handle: (map['handle'] as String?) ?? '',
      url: (rawUrl != null && rawUrl.isNotEmpty) ? rawUrl : null,
      comingSoon: map['comingSoon'] == true,
    );
  }
}

/// Pure-FOSS voluntary sponsorship and community links service.
class SupportService {
  SupportService._internal();
  static final SupportService instance = SupportService._internal();

  static const String _envDonateUrl = String.fromEnvironment('PARABOLA_DONATE_URL');
  static const String _envGithubSponsorsUrl =
      String.fromEnvironment('PARABOLA_GITHUB_SPONSORS_URL');

  static String? _validHttpUrl(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed != null &&
        (trimmed.startsWith('https://') || trimmed.startsWith('http://'))) {
      return trimmed;
    }
    return null;
  }

  static String get defaultDonateUrl =>
      _validHttpUrl(_envDonateUrl) ?? kDefaultDonateUrl;

  static List<SupportLinkOption> get defaultSupportLinks {
    final gh = _validHttpUrl(_envGithubSponsorsUrl);
    return [
      const SupportLinkOption(
        id: 'patreon',
        label: 'Patreon',
        kind: 'sponsor',
        handle: 'patreon.com/departmentoftheunseen',
        url: kPatreonDonateUrl,
      ),
      const SupportLinkOption(
        id: 'kofi',
        label: 'Ko-fi',
        kind: 'sponsor',
        handle: 'ko-fi.com/departmentoftheunseen',
        url: kKofiDonateUrl,
      ),
      const SupportLinkOption(
        id: 'strike',
        label: 'Strike',
        kind: 'sponsor',
        handle: 'strike.me/@pumpkinhead',
        url: kStrikeDonateUrl,
      ),
      const SupportLinkOption(
        id: 'cashapp',
        label: 'Cash App',
        kind: 'sponsor',
        handle: kCashAppHandle,
        url: kCashAppDonateUrl,
      ),
      SupportLinkOption(
        id: 'github_sponsors',
        label: 'GitHub Sponsors',
        kind: 'sponsor',
        handle: gh != null ? 'GitHub Sponsors' : 'Link to come',
        url: gh,
        comingSoon: gh == null,
      ),
      const SupportLinkOption(
        id: 'x_social',
        label: 'X',
        kind: 'social',
        handle: kXSocialHandle,
        url: kXSocialUrl,
      ),
    ];
  }

  static List<SupportLinkOption> currentSupportLinks() {
    try {
      if (ParabolaBridge.isAvailable) {
        final ffiLinks = ParabolaBridge().getSupportLinks();
        if (ffiLinks.isNotEmpty) {
          return ffiLinks.map(SupportLinkOption.fromMap).toList();
        }
      }
    } catch (_) {}
    return defaultSupportLinks;
  }
}
