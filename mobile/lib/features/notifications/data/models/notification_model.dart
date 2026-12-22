enum AppNotificationType {
  aiAdvisor('AI_ADVISOR'),
  weather('WEATHER'),
  system('SYSTEM'),
  government('GOVERNMENT'),
  disease('DISEASE');

  const AppNotificationType(this.wireValue);

  final String wireValue;

  static AppNotificationType fromWire(dynamic value) {
    final wire = value?.toString().trim().toUpperCase() ?? '';

    for (final type in values) {
      if (type.wireValue == wire) return type;
    }

    return AppNotificationType.system;
  }
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.message,
    required this.type,
    required this.priority,
    required this.isRead,
    required this.createdAt,
    this.activityId,
  });

  final String id;
  final String title;
  final String message;
  final AppNotificationType type;
  final String priority;
  final bool isRead;
  final DateTime? createdAt;
  final String? activityId;

  AppNotification copyWith({bool? isRead}) {
    return AppNotification(
      id: id,
      title: title,
      message: message,
      type: type,
      priority: priority,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt,
      activityId: activityId,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'message': message,
    'type': type.wireValue,
    'priority': priority,
    'is_read': isRead,
    'created_at': createdAt?.toIso8601String(),
    'activity_id': activityId,
  };

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    return AppNotification(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
      type: AppNotificationType.fromWire(json['type']),
      priority: json['priority']?.toString() ?? 'MEDIUM',
      isRead: json['is_read'] == true,
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? ''),
      activityId: json['activity_id']?.toString(),
    );
  }
}
