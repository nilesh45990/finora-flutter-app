class GoalPreset {
  final String id;
  final String name;
  final double targetAmount;
  final int months;
  final String priority;
  final String icon;
  final String color;
  final String notes;

  const GoalPreset({
    required this.id,
    required this.name,
    required this.targetAmount,
    required this.months,
    required this.priority,
    required this.icon,
    required this.color,
    required this.notes,
  });
}

const goalIcons = ['💼', '🏠', '✈️', '🎓', '🚗', '💻', '🐷', '❤️', '🎯', '🌟'];
const goalColors = [
  '#6C5CE7',
  '#22C55E',
  '#EF4444',
  '#3B82F6',
  '#F59E0B',
  '#EC4899',
];

const goalPresets = [
  GoalPreset(
    id: 'emergency',
    name: 'Emergency Fund',
    targetAmount: 100000,
    months: 12,
    priority: 'HIGH',
    icon: '🐷',
    color: '#22C55E',
    notes: 'Build a reserve for unexpected expenses.',
  ),
  GoalPreset(
    id: 'vacation',
    name: 'Vacation',
    targetAmount: 50000,
    months: 6,
    priority: 'MEDIUM',
    icon: '✈️',
    color: '#3B82F6',
    notes: 'Save for travel, accommodation, and activities.',
  ),
  GoalPreset(
    id: 'home',
    name: 'Home Down Payment',
    targetAmount: 500000,
    months: 36,
    priority: 'HIGH',
    icon: '🏠',
    color: '#6C5CE7',
    notes: 'Save toward a down payment on a home.',
  ),
  GoalPreset(
    id: 'education',
    name: 'Education Fund',
    targetAmount: 200000,
    months: 24,
    priority: 'HIGH',
    icon: '🎓',
    color: '#F59E0B',
    notes: 'Set aside money for tuition, courses, and learning materials.',
  ),
  GoalPreset(
    id: 'car',
    name: 'New Car',
    targetAmount: 300000,
    months: 24,
    priority: 'MEDIUM',
    icon: '🚗',
    color: '#EF4444',
    notes: 'Save toward a car purchase or down payment.',
  ),
  GoalPreset(
    id: 'laptop',
    name: 'New Laptop',
    targetAmount: 60000,
    months: 6,
    priority: 'LOW',
    icon: '💻',
    color: '#EC4899',
    notes: 'Save for a laptop and essential accessories.',
  ),
];

GoalPreset? goalPresetById(String? id) {
  for (final preset in goalPresets) {
    if (preset.id == id) return preset;
  }
  return null;
}

DateTime addGoalMonths(DateTime value, int months) {
  final targetMonth = value.month - 1 + months;
  final year = value.year + targetMonth ~/ 12;
  final month = targetMonth % 12 + 1;
  final lastDay = DateTime(year, month + 1, 0).day;
  return DateTime(year, month, value.day.clamp(1, lastDay));
}
