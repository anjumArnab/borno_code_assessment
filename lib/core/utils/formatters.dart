String formatTime(int totalSeconds) {
  final seconds = totalSeconds < 0 ? 0 : totalSeconds;
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final secs = seconds % 60;
  String two(int value) => value.toString().padLeft(2, '0');
  if (hours > 0) return '$hours:${two(minutes)}:${two(secs)}';
  return '$minutes:${two(secs)}';
}

String formatRelativeTime(DateTime? time, {DateTime? now}) {
  if (time == null) return 'Never';
  final reference = now ?? DateTime.now();
  final difference = reference.difference(time.toLocal());
  if (difference.isNegative || difference.inSeconds < 10) return 'Just now';
  if (difference.inSeconds < 60) return '${difference.inSeconds}s ago';
  if (difference.inMinutes < 60) return '${difference.inMinutes} min ago';
  if (difference.inHours < 24) return '${difference.inHours} hr ago';
  if (difference.inDays == 1) return 'Yesterday';
  if (difference.inDays < 7) return '${difference.inDays} days ago';
  final local = time.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '${local.year}-$month-$day';
}

String formatLessonType(String type) {
  switch (type) {
    case 'video':
      return 'Video';
    case 'audio':
      return 'Audio';
    case 'article':
      return 'Article';
    case 'pdf':
      return 'PDF';
    default:
      return type.isEmpty ? 'Lesson' : type[0].toUpperCase() + type.substring(1);
  }
}

String formatPrice(int price) {
  if (price <= 0) return 'Free';
  return '৳$price';
}

String formatLevel(String level) {
  if (level.isEmpty) return level;
  return level[0].toUpperCase() + level.substring(1);
}
