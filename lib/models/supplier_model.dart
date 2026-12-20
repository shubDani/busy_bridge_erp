class SupplierModel {
  final String id;
  final String name;
  final String phone;
  final String companyName;
  final String category;
  final String notes;
  final DateTime lastUsedAt;

  SupplierModel({
    required this.id,
    required this.name,
    required this.phone,
    this.companyName = '',
    this.category = 'General Hardware',
    this.notes = '',
    DateTime? lastUsedAt,
  }) : lastUsedAt = lastUsedAt ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'phone': phone,
        'companyName': companyName,
        'category': category,
        'notes': notes,
        'lastUsedAt': lastUsedAt.toIso8601String(),
      };

  factory SupplierModel.fromMap(Map<String, dynamic> map, [String? id]) {
    return SupplierModel(
      id: id ?? (map['id'] ?? '').toString(),
      name: (map['name'] ?? '').toString(),
      phone: (map['phone'] ?? '').toString(),
      companyName: (map['companyName'] ?? map['company_name'] ?? '').toString(),
      category: (map['category'] ?? 'General Hardware').toString(),
      notes: (map['notes'] ?? '').toString(),
      lastUsedAt: map['lastUsedAt'] != null
          ? DateTime.tryParse(map['lastUsedAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  String get cleanPhone {
    String p = phone.trim();
    p = p.replaceAll(RegExp(r'[^0-9+]'), '');
    if (p.startsWith('0')) p = p.substring(1);
    if (!p.startsWith('+') && p.length == 10) {
      p = '+91$p';
    }
    return p;
  }

  String get displayTitle {
    if (companyName.isNotEmpty && companyName != name) {
      return '$name ($companyName)';
    }
    return name;
  }
}

