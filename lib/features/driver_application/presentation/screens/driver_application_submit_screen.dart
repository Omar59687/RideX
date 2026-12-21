import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:file_picker/file_picker.dart';
import 'package:mime/mime.dart';
import 'package:storage_client/storage_client.dart';
import 'package:ridex/core/providers/session_providers.dart';
import 'package:ridex/core/services/supabase/supabase_client_provider.dart';

/// Authenticated submission adapter for the canonical Rider-to-Driver RPC.
/// Documents are uploaded to a private Storage bucket before the canonical
/// application RPC is dispatched.
class DriverApplicationSubmitScreen extends ConsumerStatefulWidget {
  const DriverApplicationSubmitScreen({super.key});

  @override
  ConsumerState<DriverApplicationSubmitScreen> createState() =>
      _DriverApplicationSubmitScreenState();
}

class _DriverApplicationSubmitScreenState
    extends ConsumerState<DriverApplicationSubmitScreen> {
  final _form = GlobalKey<FormState>();
  final _make = TextEditingController();
  final _model = TextEditingController();
  final _color = TextEditingController();
  final _plate = TextEditingController();
  final _seats = TextEditingController(text: '4');
  final _license = TextEditingController();
  String? _licenseObject;
  String? _registrationObject;
  String? _licenseFileName;
  String? _registrationFileName;
  bool _busy = false;
  String? _error;
  String _type = 'economy';

  @override
  void dispose() {
    for (final c in [
      _make,
      _model,
      _color,
      _plate,
      _seats,
      _license,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Apply to drive')),
        body: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                  'Vehicle and Driver details are reviewed by RideX Admin. Your vehicle stays inactive until approval and eligibility checks are complete.'),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration:
                    const InputDecoration(labelText: 'Vehicle category'),
                items: const [
                  DropdownMenuItem(value: 'economy', child: Text('Economy')),
                  DropdownMenuItem(value: 'comfort', child: Text('Comfort')),
                  DropdownMenuItem(value: 'xl', child: Text('XL')),
                ],
                onChanged: _busy ? null : (v) => setState(() => _type = v!),
              ),
              _field(_make, 'Vehicle make'),
              _field(_model, 'Vehicle model'),
              _field(_color, 'Vehicle color'),
              _field(_plate, 'Registration plate'),
              _field(_seats, 'Seat capacity', number: true),
              _field(_license, 'Driver license number'),
              const SizedBox(height: 12),
              const Text(
                  'Required documents are stored privately and visible to you and authorized Admin reviewers.'),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _pickAndUpload(license: true),
                icon: const Icon(Icons.upload_file_outlined),
                label: Text(_licenseFileName ?? 'Upload Driver license'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _pickAndUpload(license: false),
                icon: const Icon(Icons.upload_file_outlined),
                label: Text(
                    _registrationFileName ?? 'Upload vehicle registration'),
              ),
              if (_error != null)
                Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(_busy ? 'Submitting…' : 'Submit application'),
              ),
            ],
          ),
        ),
      );

  Widget _field(TextEditingController controller, String label,
          {bool number = false}) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextFormField(
          controller: controller,
          keyboardType: number ? TextInputType.number : TextInputType.text,
          decoration: InputDecoration(labelText: label),
          validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
        ),
      );

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) {
      return;
    }
    if (_licenseObject == null || _registrationObject == null) {
      setState(
          () => _error = 'Upload both required documents before submitting.');
      return;
    }
    final client = ref.read(supabaseClientProvider);
    final user = ref.read(sessionControllerProvider).user;
    if (client == null ||
        user == null ||
        client.auth.currentUser?.id != user.id) {
      setState(() => _error = 'An authenticated Rider session is required.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await client.rpc('rider_submit_driver_application', params: {
        'vehicle_type': _type,
        'vehicle_make': _make.text.trim(),
        'vehicle_model': _model.text.trim(),
        'vehicle_color': _color.text.trim(),
        'vehicle_registration_plate': _plate.text.trim(),
        'vehicle_seat_capacity': int.parse(_seats.text.trim()),
        'vehicle_model_year': null,
        'driver_license_number': _license.text.trim(),
        'license_object_key': _licenseObject,
        'registration_object_key': _registrationObject,
      });
      if (!mounted || client.auth.currentUser?.id != user.id) {
        return;
      }
      await ref.read(sessionControllerProvider.notifier).refreshSession();
      if (mounted) context.go('/driver/application');
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Application could not be submitted. Verify the required details and private document keys, then retry.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickAndUpload({required bool license}) async {
    final client = ref.read(supabaseClientProvider);
    final user = ref.read(sessionControllerProvider).user;
    if (client == null ||
        user == null ||
        client.auth.currentUser?.id != user.id) {
      setState(() => _error = 'An authenticated Rider session is required.');
      return;
    }
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
        withData: true,
        allowMultiple: false,
      );
      if (result == null || result.files.single.bytes == null) return;
      final file = result.files.single;
      if (file.size > 10 * 1024 * 1024) {
        setState(() => _error = 'Each document must be 10 MB or smaller.');
        return;
      }
      setState(() {
        _busy = true;
        _error = null;
      });
      final path =
          '${user.id}/${DateTime.now().microsecondsSinceEpoch}_${license ? 'license' : 'registration'}.${file.extension!.toLowerCase()}';
      await client.storage.from('driver-applications').uploadBinary(
            path,
            file.bytes!,
            fileOptions: FileOptions(
              contentType:
                  lookupMimeType(file.name) ?? 'application/octet-stream',
            ),
          );
      if (!mounted || client.auth.currentUser?.id != user.id) return;
      setState(() {
        if (license) {
          _licenseObject = path;
          _licenseFileName = file.name;
        } else {
          _registrationObject = path;
          _registrationFileName = file.name;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'The document could not be uploaded. Check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
