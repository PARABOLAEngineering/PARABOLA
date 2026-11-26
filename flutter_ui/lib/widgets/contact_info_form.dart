import 'package:flutter/material.dart';

import '../ffi_bridge.dart';
import '../theme.dart';

/// Shared designation chip bar for Self, Personal, Client, or Event charts.
class SubjectDesignationPicker extends StatelessWidget {
  final String selectedDesignation;
  final ValueChanged<String> onSelected;
  final String? chipKeyPrefix;
  final double spacing;

  const SubjectDesignationPicker({
    super.key,
    required this.selectedDesignation,
    required this.onSelected,
    this.chipKeyPrefix,
    this.spacing = 6,
  });

  static const List<(String, String)> kOptions = [
    ('self', 'Self (Investigator)'),
    ('personal', 'Personal'),
    ('client', 'Client'),
    ('event', 'Event'),
  ];

  @override
  Widget build(BuildContext context) {
    final styled = chipKeyPrefix != null;
    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      children: [
        for (final d in kOptions)
          ChoiceChip(
            key: styled ? Key('$chipKeyPrefix${d.$1}') : null,
            label: Text(
              d.$2,
              style: styled
                  ? TextStyle(
                      color: selectedDesignation == d.$1
                          ? AppTheme.background
                          : AppTheme.text,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    )
                  : null,
            ),
            selected: selectedDesignation == d.$1,
            selectedColor: styled
                ? (d.$1 == 'client' ? AppTheme.gold : AppTheme.primary)
                : null,
            backgroundColor: styled ? AppTheme.surface : null,
            onSelected: (_) => onSelected(d.$1),
          ),
      ],
    );
  }
}

/// Manages the 11 contact/address controllers shared across Create Case and
/// Case Workspace contact editing dialogs.
class ContactInfoFormController {
  final TextEditingController fullName = TextEditingController();
  final TextEditingController phone = TextEditingController();
  final TextEditingController email = TextEditingController();
  final TextEditingController streetAddress = TextEditingController();
  final TextEditingController city = TextEditingController();
  final TextEditingController region = TextEditingController();
  final TextEditingController postalCode = TextEditingController();
  final TextEditingController country = TextEditingController();
  final TextEditingController organization = TextEditingController();
  final TextEditingController websiteOrHandle = TextEditingController();
  final TextEditingController notes = TextEditingController();

  void populateFrom(ChartContactInfo ci) {
    fullName.text = ci.fullName ?? '';
    phone.text = ci.phone ?? '';
    email.text = ci.email ?? '';
    streetAddress.text = ci.streetAddress ?? '';
    city.text = ci.city ?? '';
    region.text = ci.region ?? '';
    postalCode.text = ci.postalCode ?? '';
    country.text = ci.country ?? '';
    organization.text = ci.organization ?? '';
    websiteOrHandle.text = ci.websiteOrHandle ?? '';
    notes.text = ci.notes ?? '';
  }

  void populateFromSystemContact(Map<String, dynamic> picked) {
    void assign(TextEditingController c, String key) {
      final v = (picked[key] as String?)?.trim() ?? '';
      if (v.isNotEmpty) c.text = v;
    }

    assign(fullName, 'fullName');
    assign(phone, 'phone');
    assign(email, 'email');
    assign(streetAddress, 'streetAddress');
    assign(city, 'city');
    assign(region, 'region');
    assign(postalCode, 'postalCode');
    assign(country, 'country');
    assign(organization, 'organization');
    assign(notes, 'notes');
  }

  ChartContactInfo toContactInfo() {
    String? opt(TextEditingController c) {
      final t = c.text.trim();
      return t.isEmpty ? null : t;
    }

    return ChartContactInfo(
      fullName: opt(fullName),
      phone: opt(phone),
      email: opt(email),
      streetAddress: opt(streetAddress),
      city: opt(city),
      region: opt(region),
      postalCode: opt(postalCode),
      country: opt(country),
      organization: opt(organization),
      websiteOrHandle: opt(websiteOrHandle),
      notes: opt(notes),
    );
  }

  ChartContactInfo? toOptionalInfo() {
    final info = toContactInfo();
    return info.isEmpty ? null : info;
  }

  void dispose() {
    for (final c in [
      fullName,
      phone,
      email,
      streetAddress,
      city,
      region,
      postalCode,
      country,
      organization,
      websiteOrHandle,
      notes,
    ]) {
      c.dispose();
    }
  }
}

/// Standard form fields bound to a [ContactInfoFormController].
class ContactInfoFormFields extends StatelessWidget {
  final ContactInfoFormController controller;
  final bool compactStyle;
  final String fullNameLabel;

  const ContactInfoFormFields({
    super.key,
    required this.controller,
    this.compactStyle = false,
    this.fullNameLabel = 'Full Name',
  });

  Widget _field(String label, TextEditingController ctrl) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: ctrl,
        style: TextStyle(color: AppTheme.text, fontSize: 13),
        decoration: compactStyle
            ? InputDecoration(
                labelText: label,
                labelStyle: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                isDense: true,
                filled: true,
                fillColor: AppTheme.surfaceHighlight,
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              )
            : InputDecoration(
                labelText: label,
                isDense: true,
              ),
      ),
    );
  }

  Widget _pair(
    String labelA,
    TextEditingController ctrlA,
    String labelB,
    TextEditingController ctrlB,
  ) =>
      Row(
        children: [
          Expanded(child: _field(labelA, ctrlA)),
          const SizedBox(width: 8),
          Expanded(child: _field(labelB, ctrlB)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (compactStyle) ...[
          _field(fullNameLabel, controller.fullName),
          _pair('Phone', controller.phone, 'Email', controller.email),
        ] else ...[
          _field(fullNameLabel, controller.fullName),
          _field('Phone', controller.phone),
          _field('Email', controller.email),
        ],
        _field('Street Address', controller.streetAddress),
        _pair('City', controller.city, 'State / Region', controller.region),
        _pair('Postal Code', controller.postalCode, 'Country',
            controller.country),
        if (compactStyle)
          _pair('Organization', controller.organization, 'Website / Handle',
              controller.websiteOrHandle)
        else ...[
          _field('Organization', controller.organization),
          _field('Website / Handle', controller.websiteOrHandle),
        ],
        _field('Contact Notes', controller.notes),
      ],
    );
  }
}
