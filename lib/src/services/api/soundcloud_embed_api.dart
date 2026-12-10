import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_oembed/src/models/params/soundcloud_embed_params.dart';
import 'package:flutter_oembed/src/services/api/base_embed_api.dart';
import 'package:flutter_oembed/src/utils/embed_errors.dart';
import 'package:flutter_oembed/src/models/configs/embed_config.dart';

/// OEmbed API client for SoundCloud.
class SoundCloudEmbedApi extends BaseEmbedApi {
  const SoundCloudEmbedApi(this.width, {this.soundCloudParams});

  final double width;
  final SoundCloudEmbedParams? soundCloudParams;

  @override
  String get baseUrl => 'https://soundcloud.com/oembed';

  @override
  Uri constructUrl(
    String url, {
    String locale = 'en',
    Brightness brightness = Brightness.light,
    Map<String, String>? queryParameters,
    EmbedConfig? config,
  }) {
    final params = {
      'url': url,
      'format': 'json',
      'maxwidth': width.toInt().toString(),
    };

    if (soundCloudParams != null) {
      params.addAll(soundCloudParams!.toMap());
    }

    if (queryParameters != null) {
      params.addAll(queryParameters);
    }

    final proxyUrl = config?.proxyUrl;
    final resolvedBaseUrl = proxyUrl != null ? '$proxyUrl/$baseUrl' : baseUrl;

    return Uri.parse(resolvedBaseUrl).replace(
      queryParameters: params,
    );
  }

  @override
  Exception handleErrorResponse(http.Response response) {
    if (response.statusCode == 404) return const EmbedDataNotFoundException();
    return const EmbedApisException();
  }
}
