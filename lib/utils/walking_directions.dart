import 'package:url_launcher/url_launcher.dart';

import 'package:beepgo_customer/gui/widgets/in_app_banner.dart';
import 'package:beepgo_customer/model/stop.dart';

/// The Google Maps link that walks the customer to a stop, or null when the stop has no location.
Uri? walkingDirectionsUri(Stop? stop) {
  final lat = double.tryParse(stop?.lat ?? '');
  final lng = double.tryParse(stop?.lng ?? '');
  if (lat == null || lng == null || (lat == 0 && lng == 0)) return null;
  return Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': '$lat,$lng',
    'travelmode': 'walking',
  });
}

/// Opens Google Maps (or the browser when it isn't installed) with the way to the pickup stop.
Future<void> openWalkingDirections(Stop? stop, {required bool isArabic}) async {
  final uri = walkingDirectionsUri(stop);
  if (uri == null) return;
  bool opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  if (!opened) {
    InAppBanner.show(
      title: isArabic ? 'تعذر فتح الخرائط، حاول مرة أخرى' : "Couldn't open Maps, please try again",
      type: InAppBannerType.error,
    );
  }
}
