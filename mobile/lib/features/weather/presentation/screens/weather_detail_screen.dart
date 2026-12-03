import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme/app_colors.dart';
import '../../data/models/weather_model.dart';
import '../../providers/weather_provider.dart';

class WeatherDetailScreen extends StatelessWidget {
  const WeatherDetailScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundLight,
      body: CustomScrollView(
        slivers: [
          _buildSliverAppBar(context),
          SliverToBoxAdapter(
            child: _buildBody(context),
          ),
        ],
      ),
    );
  }

  Widget _buildSliverAppBar(BuildContext context) {
    final provider = context.watch<WeatherProvider>();

    return SliverAppBar(
      backgroundColor: AppColors.surfaceLight,
      surfaceTintColor: Colors.transparent,
      pinned: true,
      expandedHeight: 0,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary),
        onPressed: () => context.pop(),
      ),
      title: const Text(
        'Weather',
        style: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w800,
        ),
      ),
      actions: [
        if (provider.isLoading)
          const Padding(
            padding: EdgeInsets.only(right: 16),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
            ),
          )
        else
          IconButton(
            key: const Key('weather_detail_refresh'),
            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
            onPressed: () => provider.loadCurrentWeather(),
          ),
      ],
    );
  }

  Widget _buildBody(BuildContext context) {
    final provider = context.watch<WeatherProvider>();
    final weather = provider.weather;

    if (weather == null) {
      return _buildEmpty(context, provider);
    }

    return _WeatherDetailContent(weather: weather, provider: provider);
  }

  Widget _buildEmpty(BuildContext context, WeatherProvider provider) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 48),
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: AppColors.primarySurface,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.cloud_off_rounded,
              size: 34,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'No weather data',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Weather data is not available for your current location. '
            'Make sure your farm has coordinates set or device location is enabled.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            key: const Key('weather_detail_load_button'),
            onPressed: provider.isLoading
                ? null
                : () => provider.loadCurrentWeather(),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text(provider.isLoading ? 'Loading…' : 'Load Weather'),
          ),
          if (provider.errorMessage != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.error.withValues(alpha: 0.15)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded, size: 18, color: AppColors.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      provider.errorMessage!,
                      style: const TextStyle(
                        color: AppColors.error,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WeatherDetailContent extends StatelessWidget {
  const _WeatherDetailContent({required this.weather, required this.provider});

  final CurrentWeatherModel weather;
  final WeatherProvider provider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildHeroSection(context),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          child: Column(
            children: [
              _buildLocationSection(context),
              const SizedBox(height: 12),
              _buildMetricsGrid(context),
              const SizedBox(height: 12),
              _buildSunSection(context),
              const SizedBox(height: 12),
              _buildSourceSection(context),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHeroSection(BuildContext context) {
    final condition = weather.weatherCondition;
    final icon = _detailIcon(condition);
    final gradientColors = _conditionGradient(condition);
    final animate = !MediaQuery.disableAnimationsOf(context);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.fromLTRB(22, 24, 22, 26),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            gradientColors[0],
            gradientColors[1],
          ],
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: gradientColors[0].withValues(alpha: 0.28),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 30, color: Colors.white),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.access_time_rounded, size: 12, color: Colors.white70),
                    const SizedBox(width: 5),
                    Text(
                      weather.lastUpdated != null
                          ? _formatTime(weather.lastUpdated!)
                          : 'Live',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      condition,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Feels like '
                      '${weather.feelsLike?.round() ?? weather.temperature.round()}°C',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              TweenAnimationBuilder<double>(
                tween: Tween(
                  begin: 0,
                  end: weather.temperature.roundToDouble(),
                ),
                duration: Duration(milliseconds: animate ? 700 : 0),
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => Text(
                  '${value.round()}°',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 64,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -2,
                    height: 1,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLocationSection(BuildContext context) {
    // Primary label is the resolved location (prefers the farm's saved
    // address when one was supplied); the weather provider's own place
    // name is shown below when it differs.
    final location = weather.location;
    final providerLocation = weather.providerLocation;
    final showProvider = providerLocation != null &&
        providerLocation.trim().isNotEmpty &&
        providerLocation.trim() != location.trim();
    final hasCoords = weather.latitude != 0 || weather.longitude != 0;

    return _DetailCard(
      title: 'Location',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.location_on_rounded, size: 18, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  location.trim().isEmpty ? 'Unknown location' : location,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (showProvider) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Text(
                'Provider: $providerLocation',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 11.5,
                ),
              ),
            ),
          ],
          if (hasCoords) ...[
            const SizedBox(height: 10),
            const Divider(height: 1, color: AppColors.borderLight),
            const SizedBox(height: 10),
            Row(
              children: [
                _LocationPart(
                  label: 'Lat',
                  value: '${weather.latitude.toStringAsFixed(5)}°N',
                ),
                const SizedBox(width: 24),
                _LocationPart(
                  label: 'Lon',
                  value: '${weather.longitude.toStringAsFixed(5)}°E',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMetricsGrid(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 2, bottom: 10),
          child: Text(
            'Measurements',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
        ),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.1,
          children: [
            _MetricTile(
              icon: Icons.water_drop_outlined,
              label: 'Humidity',
              value: weather.humidity != null ? '${weather.humidity}%' : '--',
            ),
            _MetricTile(
              icon: Icons.umbrella_outlined,
              label: 'Rain chance',
              value: weather.rainProbability != null ? '${weather.rainProbability}%' : '--',
            ),
            _MetricTile(
              icon: Icons.air_rounded,
              label: 'Wind',
              value: '${weather.windSpeed.round()} km/h',
            ),
            _MetricTile(
              icon: Icons.compress_rounded,
              label: 'Pressure',
              value: weather.pressure != null ? '${weather.pressure!.round()} mb' : '--',
            ),
            _MetricTile(
              icon: Icons.wb_sunny_outlined,
              label: 'UV Index',
              value: weather.uvIndex != null ? '${weather.uvIndex!.round()}' : '--',
            ),
            _MetricTile(
              icon: Icons.visibility_outlined,
              label: 'Visibility',
              value: weather.visibility != null ? '${weather.visibility!.round()} km' : '--',
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSunSection(BuildContext context) {
    final sunrise = weather.sunrise;
    final sunset = weather.sunset;

    return _DetailCard(
      title: 'Sun & Daylight',
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _SunTimeItem(
                  icon: Icons.wb_sunny_rounded,
                  label: 'Sunrise',
                  time: sunrise != null ? _formatTime(sunrise) : null,
                  color: const Color(0xFFE8890C),
                ),
              ),
              Container(
                width: 1,
                height: 48,
                color: AppColors.borderLight,
              ),
              Expanded(
                child: _SunTimeItem(
                  icon: Icons.nightlight_round,
                  label: 'Sunset',
                  time: sunset != null ? _formatTime(sunset) : null,
                  color: const Color(0xFF5C6BC0),
                ),
              ),
            ],
          ),
          if (sunrise != null && sunset != null) ...[
            const SizedBox(height: 16),
            _buildSunTimeline(sunrise, sunset),
          ],
        ],
      ),
    );
  }

  Widget _buildSunTimeline(DateTime sunrise, DateTime sunset) {
    final now = DateTime.now();
    final total = sunset.difference(sunrise).inMinutes;
    final elapsed = now.difference(sunrise).inMinutes;

    final progress = (elapsed / total).clamp(0.0, 1.0);

    return Column(
      children: [
        Stack(
          children: [
            // Gradient daylight track (warm → dusk).
            Container(
              height: 6,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFFFFB74D),
                    Color(0xFFFF9800),
                    Color(0xFF7E57C2),
                  ],
                ),
              ),
            ),
            // Elapsed marker over the track.
            Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: progress,
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: Colors.white.withValues(alpha: 0.55),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _formatTime(sunrise),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              _durationLabel(sunrise, sunset),
              style: const TextStyle(
                color: AppColors.textHint,
                fontSize: 10,
              ),
            ),
            Text(
              _formatTime(sunset),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSourceSection(BuildContext context) {
    final source = provider.sourceLabel;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.cloud_outlined,
            size: 17,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              source,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (weather.lastUpdated != null)
            Text(
              'Updated ${_formatRelative(weather.lastUpdated!)}',
              style: const TextStyle(
                color: AppColors.textHint,
                fontSize: 11,
              ),
            ),
        ],
      ),
    );
  }

  // ---- helpers ----

  IconData _detailIcon(String condition) {
    final c = condition.toLowerCase();
    if (c.contains('thunder') || c.contains('storm')) return Icons.thunderstorm_rounded;
    if (c.contains('snow')) return Icons.ac_unit_rounded;
    if (c.contains('rain') || c.contains('drizzle') || c.contains('shower')) return Icons.water_drop_rounded;
    if (c.contains('fog') || c.contains('mist') || c.contains('haze')) return Icons.foggy;
    if (c.contains('cloud') || c.contains('overcast')) return Icons.cloud_rounded;
    if (c.contains('clear') || c.contains('sun')) return Icons.wb_sunny_rounded;
    return Icons.wb_cloudy_rounded;
  }

  List<Color> _conditionGradient(String condition) {
    final c = condition.toLowerCase();
    if (c.contains('thunder') || c.contains('storm')) return [const Color(0xFF37474F), const Color(0xFF455A64)];
    if (c.contains('rain') || c.contains('drizzle')) return [const Color(0xFF1565C0), const Color(0xFF1976D2)];
    if (c.contains('fog') || c.contains('mist') || c.contains('haze')) return [const Color(0xFF78909C), const Color(0xFF90A4AE)];
    if (c.contains('cloud') || c.contains('overcast')) return [const Color(0xFF607D8B), const Color(0xFF78909C)];
    if (c.contains('clear') || c.contains('sun')) return [const Color(0xFF0288D1), const Color(0xFF03A9F4)];
    return [AppColors.primary, AppColors.primaryDark];
  }

  /// Formats [dt] using the wall-clock time of its own UTC offset —
  /// i.e. the timezone it was sent in — not the device's local timezone.
  ///
  /// Dart's [DateTime.hour] on an offset-bearing value returns the
  /// *device's* local hour, so an IST sunrise (06:22+05:30) displayed on
  /// a UTC device would read 12:52 AM. Shifting by the value's own
  /// offset keeps the displayed time correct on any device.
  String _formatTime(DateTime dt) {
    final (h24, m) = _wallClock(dt);
    final h = h24 % 12 == 0 ? 12 : h24 % 12;
    final p = h24 >= 12 ? 'PM' : 'AM';
    return '$h:$m $p';
  }

  (int, String) _wallClock(DateTime dt) {
    final utc = dt.toUtc();
    final totalMinutes =
        (utc.hour * 60 + utc.minute + dt.timeZoneOffset.inMinutes) % 1440;
    final minute = (totalMinutes % 60).toString().padLeft(2, '0');
    return (totalMinutes ~/ 60, minute);
  }

  String _formatRelative(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  String _durationLabel(DateTime sunrise, DateTime sunset) {
    final dur = sunset.difference(sunrise);
    final h = dur.inHours;
    final m = dur.inMinutes % 60;
    return '${h}h ${m}m daylight';
  }
}

// ---- widgets ----

class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 13),
          child,
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.primarySurface,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 17, color: AppColors.primary),
          ),
          const Spacer(),
          Text(
            value,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _LocationPart extends StatelessWidget {
  const _LocationPart({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _SunTimeItem extends StatelessWidget {
  const _SunTimeItem({
    required this.icon,
    required this.label,
    required this.time,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String? time;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icon, size: 26, color: color),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          time ?? '--:--',
          style: TextStyle(
            color: time != null ? AppColors.textPrimary : AppColors.textHint,
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
