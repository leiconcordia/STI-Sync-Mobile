import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sti_sync/shared/providers/providers.dart';
import '../repositories/password_state_repository.dart';

/// Password change for students whose profile was completed before a reset.
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final current = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    current.dispose();
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final user = FirebaseAuth.instance.currentUser;
    final student = ref.read(authViewModelProvider).student;
    final next = password.text;
    if (user?.email == null || student == null || user!.isAnonymous) {
      setState(() => error = 'Please sign in again to change your password.');
      return;
    }
    if (current.text.isEmpty || next.length < 8 ||
        !RegExp(r'[A-Z]').hasMatch(next) ||
        !RegExp(r'[0-9\W_]').hasMatch(next)) {
      setState(() => error = 'Enter your current password and a new password with at least 8 characters, an uppercase letter, and a number or symbol.');
      return;
    }
    if (next == current.text || next != confirm.text) {
      setState(() => error = 'The new password must differ from the current password and match the confirmation.');
      return;
    }
    setState(() { busy = true; error = null; });
    var passwordUpdated = false;
    try {
      await user.reauthenticateWithCredential(EmailAuthProvider.credential(
        email: user.email!, password: current.text,
      ));
      await user.updatePassword(next);
      passwordUpdated = true;
      await clearTemporaryPasswordState(FirebaseFirestore.instance, user,
          FirebaseFirestore.instance.collection('students').doc(student.id));
    } catch (_) {
      if (mounted) {
        setState(() => error = passwordUpdated
          ? 'Your password changed, but your account status could not be saved. Sign in with the new password and contact SAS if the issue continues.'
          : 'Password change failed. Check your current password and connection, then try again.');
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Change password')),
    body: Center(child: SingleChildScrollView(child: Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Choose a private password to continue.'),
          const SizedBox(height: 20),
          TextField(controller: current, obscureText: true, decoration: const InputDecoration(labelText: 'Current or temporary password')),
          TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'New password')),
          TextField(controller: confirm, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm new password')),
          if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
          const SizedBox(height: 20),
          ElevatedButton(onPressed: busy ? null : submit, child: Text(busy ? 'Saving…' : 'Change password')),
          TextButton(onPressed: busy ? null : () => FirebaseAuth.instance.signOut(), child: const Text('Sign out')),
        ],
      )),
    ))),
  );
}
