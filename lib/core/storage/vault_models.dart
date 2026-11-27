import 'dart:collection';
import 'dart:convert';

/// Schema version embedded into encrypted vault records and AAD.
const int kVaultRecordSchemaVersion = 1;

/// Supported custom field types matching Figma `36 · More fields` & `40 · Choose field type`.
enum CustomFieldType {
  text('text'),
  hidden('hidden'),
  boolean('boolean');

  const CustomFieldType(this.wireValue);
  final String wireValue;

  static CustomFieldType fromWire(String value) {
    return CustomFieldType.values.firstWhere(
      (e) => e.wireValue == value,
      orElse: () => throw FormatException('Unknown CustomFieldType: $value'),
    );
  }
}

/// Arbitrary custom field attached to any vault item.
final class CustomField {
  const CustomField({
    required this.id,
    required this.name,
    required this.type,
    required this.value,
  });

  factory CustomField.fromJson(Map<String, dynamic> json) {
    return CustomField(
      id: json['id'] as String,
      name: json['name'] as String,
      type: CustomFieldType.fromWire(json['type'] as String),
      value: json['value'] as String,
    );
  }

  final String id;
  final String name;
  final CustomFieldType type;
  final String value;

  Map<String, dynamic> toJson() => _sortedMap(<String, dynamic>{
        'id': id,
        'name': name,
        'type': type.wireValue,
        'value': value,
      });
}

/// Encrypted folder organizing vault items.
final class Folder {
  const Folder({
    required this.id,
    required this.name,
    this.description,
    this.colorHex = '#C6FF3A',
    required this.createdAt,
    required this.updatedAt,
    this.syncVersion = 0,
    this.isDeleted = false,
  });

  factory Folder.fromJson(Map<String, dynamic> json) {
    return Folder(
      id: json['id'] as String,
      name: json['name'] as String,
      description: json['description'] as String?,
      colorHex: (json['colorHex'] as String?) ?? '#C6FF3A',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (json['createdAt'] as num).toInt(),
        isUtc: true,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['updatedAt'] as num).toInt(),
        isUtc: true,
      ),
      syncVersion: (json['syncVersion'] as num?)?.toInt() ?? 0,
      isDeleted: (json['isDeleted'] as bool?) ?? false,
    );
  }

  final String id;
  final String name;
  final String? description;
  final String colorHex;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int syncVersion;
  final bool isDeleted;

  Folder copyWith({
    String? name,
    String? description,
    String? colorHex,
    DateTime? updatedAt,
    int? syncVersion,
    bool? isDeleted,
  }) {
    return Folder(
      id: id,
      name: name ?? this.name,
      description: description ?? this.description,
      colorHex: colorHex ?? this.colorHex,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncVersion: syncVersion ?? this.syncVersion,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }

  Map<String, dynamic> toJson() => _sortedMap(<String, dynamic>{
        'colorHex': colorHex,
        'createdAt': createdAt.toUtc().millisecondsSinceEpoch,
        if (description != null) 'description': description,
        'id': id,
        'isDeleted': isDeleted,
        'name': name,
        'syncVersion': syncVersion,
        'updatedAt': updatedAt.toUtc().millisecondsSinceEpoch,
      });

  String toCanonicalJson() => jsonEncode(toJson());
}

/// Coarse structural type tag for a [VaultItem].
enum VaultItemType {
  login('login'),
  card('card'),
  identity('identity'),
  secureNote('secure_note');

  const VaultItemType(this.wireValue);
  final String wireValue;

  static VaultItemType fromWire(String value) {
    return VaultItemType.values.firstWhere(
      (e) => e.wireValue == value,
      orElse: () => throw FormatException('Unknown VaultItemType: $value'),
    );
  }
}

/// Base sealed class for all encrypted vault items.
sealed class VaultItem {
  const VaultItem({
    required this.id,
    required this.name,
    this.folderId,
    this.isFavorite = false,
    this.notes,
    this.customFields = const <CustomField>[],
    required this.createdAt,
    required this.updatedAt,
    this.lastUsedAt,
    this.syncVersion = 0,
    this.isDeleted = false,
  });

  factory VaultItem.fromJson(Map<String, dynamic> json) {
    final type = VaultItemType.fromWire(json['itemType'] as String);
    return switch (type) {
      VaultItemType.login => LoginItem.fromJson(json),
      VaultItemType.card => CardItem.fromJson(json),
      VaultItemType.identity => IdentityItem.fromJson(json),
      VaultItemType.secureNote => SecureNoteItem.fromJson(json),
    };
  }

  final String id;
  final String name;
  final String? folderId;
  final bool isFavorite;
  final String? notes;
  final List<CustomField> customFields;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? lastUsedAt;
  final int syncVersion;
  final bool isDeleted;

  VaultItemType get itemType;

  Map<String, dynamic> toJson();

  String toCanonicalJson() => jsonEncode(toJson());

  VaultItem withSyncState({
    int? syncVersion,
    bool? isDeleted,
    DateTime? updatedAt,
  });
}

/// Website/App login credential with optional TOTP 2FA secret/URI.
final class LoginItem extends VaultItem {
  const LoginItem({
    required super.id,
    required super.name,
    super.folderId,
    super.isFavorite,
    super.notes,
    super.customFields,
    required super.createdAt,
    required super.updatedAt,
    super.lastUsedAt,
    super.syncVersion,
    super.isDeleted,
    required this.username,
    required this.password,
    this.urls = const <String>[],
    this.totpSecret,
  });

  factory LoginItem.fromJson(Map<String, dynamic> json) {
    return LoginItem(
      id: json['id'] as String,
      name: json['name'] as String,
      folderId: json['folderId'] as String?,
      isFavorite: (json['isFavorite'] as bool?) ?? false,
      notes: json['notes'] as String?,
      customFields: _parseCustomFields(json['customFields']),
      createdAt: _parseEpoch(json['createdAt']),
      updatedAt: _parseEpoch(json['updatedAt']),
      lastUsedAt: json['lastUsedAt'] != null
          ? _parseEpoch(json['lastUsedAt'])
          : null,
      syncVersion: (json['syncVersion'] as num?)?.toInt() ?? 0,
      isDeleted: (json['isDeleted'] as bool?) ?? false,
      username: (json['username'] as String?) ?? '',
      password: (json['password'] as String?) ?? '',
      urls: ((json['urls'] as List<dynamic>?) ?? const <dynamic>[])
          .cast<String>(),
      totpSecret: json['totpSecret'] as String?,
    );
  }

  final String username;
  final String password;
  final List<String> urls;

  /// Base32 TOTP secret or full `otpauth://totp/...` URI.
  final String? totpSecret;

  @override
  VaultItemType get itemType => VaultItemType.login;

  @override
  LoginItem withSyncState({
    int? syncVersion,
    bool? isDeleted,
    DateTime? updatedAt,
  }) {
    return LoginItem(
      id: id,
      name: name,
      folderId: folderId,
      isFavorite: isFavorite,
      notes: notes,
      customFields: customFields,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastUsedAt: lastUsedAt,
      syncVersion: syncVersion ?? this.syncVersion,
      isDeleted: isDeleted ?? this.isDeleted,
      username: username,
      password: password,
      urls: urls,
      totpSecret: totpSecret,
    );
  }

  @override
  Map<String, dynamic> toJson() => _sortedMap(<String, dynamic>{
        'createdAt': createdAt.toUtc().millisecondsSinceEpoch,
        'customFields': customFields.map((e) => e.toJson()).toList(),
        if (folderId != null) 'folderId': folderId,
        'id': id,
        'isDeleted': isDeleted,
        'isFavorite': isFavorite,
        'itemType': itemType.wireValue,
        if (lastUsedAt != null)
          'lastUsedAt': lastUsedAt!.toUtc().millisecondsSinceEpoch,
        'name': name,
        if (notes != null) 'notes': notes,
        'password': password,
        'syncVersion': syncVersion,
        if (totpSecret != null) 'totpSecret': totpSecret,
        'updatedAt': updatedAt.toUtc().millisecondsSinceEpoch,
        'urls': urls,
        'username': username,
      });
}

/// Encrypted payment card item.
final class CardItem extends VaultItem {
  const CardItem({
    required super.id,
    required super.name,
    super.folderId,
    super.isFavorite,
    super.notes,
    super.customFields,
    required super.createdAt,
    required super.updatedAt,
    super.lastUsedAt,
    super.syncVersion,
    super.isDeleted,
    required this.cardholderName,
    required this.cardNumber,
    required this.expiryMonth,
    required this.expiryYear,
    this.cvv,
    this.brand,
    this.billingAddress,
  });

  factory CardItem.fromJson(Map<String, dynamic> json) {
    return CardItem(
      id: json['id'] as String,
      name: json['name'] as String,
      folderId: json['folderId'] as String?,
      isFavorite: (json['isFavorite'] as bool?) ?? false,
      notes: json['notes'] as String?,
      customFields: _parseCustomFields(json['customFields']),
      createdAt: _parseEpoch(json['createdAt']),
      updatedAt: _parseEpoch(json['updatedAt']),
      lastUsedAt: json['lastUsedAt'] != null
          ? _parseEpoch(json['lastUsedAt'])
          : null,
      syncVersion: (json['syncVersion'] as num?)?.toInt() ?? 0,
      isDeleted: (json['isDeleted'] as bool?) ?? false,
      cardholderName: (json['cardholderName'] as String?) ?? '',
      cardNumber: (json['cardNumber'] as String?) ?? '',
      expiryMonth: (json['expiryMonth'] as String?) ?? '',
      expiryYear: (json['expiryYear'] as String?) ?? '',
      cvv: json['cvv'] as String?,
      brand: json['brand'] as String?,
      billingAddress: json['billingAddress'] as String?,
    );
  }

  final String cardholderName;
  final String cardNumber;
  final String expiryMonth;
  final String expiryYear;
  final String? cvv;
  final String? brand;
  final String? billingAddress;

  @override
  VaultItemType get itemType => VaultItemType.card;

  @override
  CardItem withSyncState({
    int? syncVersion,
    bool? isDeleted,
    DateTime? updatedAt,
  }) {
    return CardItem(
      id: id,
      name: name,
      folderId: folderId,
      isFavorite: isFavorite,
      notes: notes,
      customFields: customFields,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastUsedAt: lastUsedAt,
      syncVersion: syncVersion ?? this.syncVersion,
      isDeleted: isDeleted ?? this.isDeleted,
      cardholderName: cardholderName,
      cardNumber: cardNumber,
      expiryMonth: expiryMonth,
      expiryYear: expiryYear,
      cvv: cvv,
      brand: brand,
      billingAddress: billingAddress,
    );
  }

  @override
  Map<String, dynamic> toJson() => _sortedMap(<String, dynamic>{
        if (billingAddress != null) 'billingAddress': billingAddress,
        if (brand != null) 'brand': brand,
        'cardNumber': cardNumber,
        'cardholderName': cardholderName,
        'createdAt': createdAt.toUtc().millisecondsSinceEpoch,
        'customFields': customFields.map((e) => e.toJson()).toList(),
        if (cvv != null) 'cvv': cvv,
        'expiryMonth': expiryMonth,
        'expiryYear': expiryYear,
        if (folderId != null) 'folderId': folderId,
        'id': id,
        'isDeleted': isDeleted,
        'isFavorite': isFavorite,
        'itemType': itemType.wireValue,
        if (lastUsedAt != null)
          'lastUsedAt': lastUsedAt!.toUtc().millisecondsSinceEpoch,
        'name': name,
        if (notes != null) 'notes': notes,
        'syncVersion': syncVersion,
        'updatedAt': updatedAt.toUtc().millisecondsSinceEpoch,
      });
}

/// Encrypted identity / government ID item.
final class IdentityItem extends VaultItem {
  const IdentityItem({
    required super.id,
    required super.name,
    super.folderId,
    super.isFavorite,
    super.notes,
    super.customFields,
    required super.createdAt,
    required super.updatedAt,
    super.lastUsedAt,
    super.syncVersion,
    super.isDeleted,
    this.firstName,
    this.middleName,
    this.lastName,
    this.username,
    this.dateOfBirth,
    this.gender,
    this.email,
    this.phone,
    this.company,
    this.addressLine1,
    this.addressLine2,
    this.city,
    this.stateOrCounty,
    this.postalCode,
    this.country,
    this.documentType,
    this.documentNumber,
    this.issuingCountry,
    this.nationality,
    this.issueDate,
    this.expiryDate,
  });

  factory IdentityItem.fromJson(Map<String, dynamic> json) {
    return IdentityItem(
      id: json['id'] as String,
      name: json['name'] as String,
      folderId: json['folderId'] as String?,
      isFavorite: (json['isFavorite'] as bool?) ?? false,
      notes: json['notes'] as String?,
      customFields: _parseCustomFields(json['customFields']),
      createdAt: _parseEpoch(json['createdAt']),
      updatedAt: _parseEpoch(json['updatedAt']),
      lastUsedAt: json['lastUsedAt'] != null
          ? _parseEpoch(json['lastUsedAt'])
          : null,
      syncVersion: (json['syncVersion'] as num?)?.toInt() ?? 0,
      isDeleted: (json['isDeleted'] as bool?) ?? false,
      firstName: json['firstName'] as String?,
      middleName: json['middleName'] as String?,
      lastName: json['lastName'] as String?,
      username: json['username'] as String?,
      dateOfBirth: json['dateOfBirth'] as String?,
      gender: json['gender'] as String?,
      email: json['email'] as String?,
      phone: json['phone'] as String?,
      company: json['company'] as String?,
      addressLine1: json['addressLine1'] as String?,
      addressLine2: json['addressLine2'] as String?,
      city: json['city'] as String?,
      stateOrCounty: json['stateOrCounty'] as String?,
      postalCode: json['postalCode'] as String?,
      country: json['country'] as String?,
      documentType: json['documentType'] as String?,
      documentNumber: json['documentNumber'] as String?,
      issuingCountry: json['issuingCountry'] as String?,
      nationality: json['nationality'] as String?,
      issueDate: json['issueDate'] as String?,
      expiryDate: json['expiryDate'] as String?,
    );
  }

  final String? firstName;
  final String? middleName;
  final String? lastName;
  final String? username;
  final String? dateOfBirth;
  final String? gender;
  final String? email;
  final String? phone;
  final String? company;
  final String? addressLine1;
  final String? addressLine2;
  final String? city;
  final String? stateOrCounty;
  final String? postalCode;
  final String? country;
  final String? documentType;
  final String? documentNumber;
  final String? issuingCountry;
  final String? nationality;
  final String? issueDate;
  final String? expiryDate;

  @override
  VaultItemType get itemType => VaultItemType.identity;

  @override
  IdentityItem withSyncState({
    int? syncVersion,
    bool? isDeleted,
    DateTime? updatedAt,
  }) {
    return IdentityItem(
      id: id,
      name: name,
      folderId: folderId,
      isFavorite: isFavorite,
      notes: notes,
      customFields: customFields,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastUsedAt: lastUsedAt,
      syncVersion: syncVersion ?? this.syncVersion,
      isDeleted: isDeleted ?? this.isDeleted,
      firstName: firstName,
      middleName: middleName,
      lastName: lastName,
      username: username,
      dateOfBirth: dateOfBirth,
      gender: gender,
      email: email,
      phone: phone,
      company: company,
      addressLine1: addressLine1,
      addressLine2: addressLine2,
      city: city,
      stateOrCounty: stateOrCounty,
      postalCode: postalCode,
      country: country,
      documentType: documentType,
      documentNumber: documentNumber,
      issuingCountry: issuingCountry,
      nationality: nationality,
      issueDate: issueDate,
      expiryDate: expiryDate,
    );
  }

  @override
  Map<String, dynamic> toJson() => _sortedMap(<String, dynamic>{
        if (addressLine1 != null) 'addressLine1': addressLine1,
        if (addressLine2 != null) 'addressLine2': addressLine2,
        if (city != null) 'city': city,
        if (company != null) 'company': company,
        if (country != null) 'country': country,
        'createdAt': createdAt.toUtc().millisecondsSinceEpoch,
        'customFields': customFields.map((e) => e.toJson()).toList(),
        if (dateOfBirth != null) 'dateOfBirth': dateOfBirth,
        if (documentNumber != null) 'documentNumber': documentNumber,
        if (documentType != null) 'documentType': documentType,
        if (email != null) 'email': email,
        if (expiryDate != null) 'expiryDate': expiryDate,
        if (firstName != null) 'firstName': firstName,
        if (folderId != null) 'folderId': folderId,
        if (gender != null) 'gender': gender,
        'id': id,
        'isDeleted': isDeleted,
        'isFavorite': isFavorite,
        if (issueDate != null) 'issueDate': issueDate,
        if (issuingCountry != null) 'issuingCountry': issuingCountry,
        'itemType': itemType.wireValue,
        if (lastName != null) 'lastName': lastName,
        if (lastUsedAt != null)
          'lastUsedAt': lastUsedAt!.toUtc().millisecondsSinceEpoch,
        if (middleName != null) 'middleName': middleName,
        'name': name,
        if (nationality != null) 'nationality': nationality,
        if (notes != null) 'notes': notes,
        if (phone != null) 'phone': phone,
        if (postalCode != null) 'postalCode': postalCode,
        if (stateOrCounty != null) 'stateOrCounty': stateOrCounty,
        'syncVersion': syncVersion,
        'updatedAt': updatedAt.toUtc().millisecondsSinceEpoch,
        if (username != null) 'username': username,
      });
}

/// Encrypted secure note item.
final class SecureNoteItem extends VaultItem {
  const SecureNoteItem({
    required super.id,
    required super.name,
    super.folderId,
    super.isFavorite,
    required super.notes,
    super.customFields,
    required super.createdAt,
    required super.updatedAt,
    super.lastUsedAt,
    super.syncVersion,
    super.isDeleted,
  });

  factory SecureNoteItem.fromJson(Map<String, dynamic> json) {
    return SecureNoteItem(
      id: json['id'] as String,
      name: json['name'] as String,
      folderId: json['folderId'] as String?,
      isFavorite: (json['isFavorite'] as bool?) ?? false,
      notes: (json['notes'] as String?) ?? '',
      customFields: _parseCustomFields(json['customFields']),
      createdAt: _parseEpoch(json['createdAt']),
      updatedAt: _parseEpoch(json['updatedAt']),
      lastUsedAt: json['lastUsedAt'] != null
          ? _parseEpoch(json['lastUsedAt'])
          : null,
      syncVersion: (json['syncVersion'] as num?)?.toInt() ?? 0,
      isDeleted: (json['isDeleted'] as bool?) ?? false,
    );
  }

  @override
  VaultItemType get itemType => VaultItemType.secureNote;

  @override
  SecureNoteItem withSyncState({
    int? syncVersion,
    bool? isDeleted,
    DateTime? updatedAt,
  }) {
    return SecureNoteItem(
      id: id,
      name: name,
      folderId: folderId,
      isFavorite: isFavorite,
      notes: notes,
      customFields: customFields,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastUsedAt: lastUsedAt,
      syncVersion: syncVersion ?? this.syncVersion,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }

  @override
  Map<String, dynamic> toJson() => _sortedMap(<String, dynamic>{
        'createdAt': createdAt.toUtc().millisecondsSinceEpoch,
        'customFields': customFields.map((e) => e.toJson()).toList(),
        if (folderId != null) 'folderId': folderId,
        'id': id,
        'isDeleted': isDeleted,
        'isFavorite': isFavorite,
        'itemType': itemType.wireValue,
        if (lastUsedAt != null)
          'lastUsedAt': lastUsedAt!.toUtc().millisecondsSinceEpoch,
        'name': name,
        'notes': notes ?? '',
        'syncVersion': syncVersion,
        'updatedAt': updatedAt.toUtc().millisecondsSinceEpoch,
      });
}

/// Encrypted local activity event matching Figma `11 · All activity`.
final class ActivityEntry {
  const ActivityEntry({
    required this.id,
    required this.title,
    required this.action,
    this.itemId,
    required this.createdAt,
  });

  factory ActivityEntry.fromJson(Map<String, dynamic> json) {
    return ActivityEntry(
      id: json['id'] as String,
      title: json['title'] as String,
      action: json['action'] as String,
      itemId: json['itemId'] as String?,
      createdAt: _parseEpoch(json['createdAt']),
    );
  }

  final String id;
  final String title;
  final String action;
  final String? itemId;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => _sortedMap(<String, dynamic>{
        'action': action,
        'createdAt': createdAt.toUtc().millisecondsSinceEpoch,
        'id': id,
        if (itemId != null) 'itemId': itemId,
        'title': title,
      });

  String toCanonicalJson() => jsonEncode(toJson());
}

List<CustomField> _parseCustomFields(Object? raw) {
  if (raw == null) return const <CustomField>[];
  return (raw as List<dynamic>)
      .map((e) => CustomField.fromJson(e as Map<String, dynamic>))
      .toList();
}

DateTime _parseEpoch(Object? raw) {
  return DateTime.fromMillisecondsSinceEpoch(
    (raw! as num).toInt(),
    isUtc: true,
  );
}

Map<String, dynamic> _sortedMap(Map<String, dynamic> input) {
  final sorted = SplayTreeMap<String, dynamic>();
  sorted.addAll(input);
  return sorted;
}
