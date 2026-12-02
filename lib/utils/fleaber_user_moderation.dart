import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '/auth/supabase_auth/auth_util.dart';
import '/backend/supabase/supabase.dart';
import '/widgets/fleaber_primary_button.dart';

/// Bloquear / denunciar — C1-302 (menu ⋮ app + Hub).
///
/// Tabelas: `user_blocks`, `user_reports` (migração 302).
///
/// [initialAction] (`block` / `report` / `unblock`) salta o menu intermédio
/// quando o caller já mostrou as opções (Hub web).
Future<void> showFleaberUserModerationMenu({
  required BuildContext context,
  required String targetUserId,
  required RelativeRect position,
  String? initialAction,
}) async {
  final tid = targetUserId.trim();
  if (tid.isEmpty || tid == currentUserUid) return;
  if (currentUserUid.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Inicia sessão para bloquear ou denunciar.')),
    );
    return;
  }

  var choice = initialAction?.trim();
  if (choice == null || choice.isEmpty) {
    choice = await showMenu<String>(
      context: context,
      position: position,
      items: const [
        PopupMenuItem(value: 'block', child: Text('Bloquear')),
        PopupMenuItem(value: 'unblock', child: Text('Desbloquear')),
        PopupMenuItem(value: 'report', child: Text('Denunciar')),
      ],
    );
  }
  if (!context.mounted || choice == null) return;

  switch (choice) {
    case 'block':
      await _confirmBlock(context, tid);
    case 'unblock':
      await _unblock(context, tid);
    case 'report':
      await _confirmReport(context, tid);
  }
}

Future<void> _confirmBlock(BuildContext context, String targetId) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Bloquear utilizador?', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
      content: Text(
        'Deixas de ver o perfil e as mensagens desta pessoa. Podes desbloquear mais tarde.',
        style: GoogleFonts.inter(height: 1.4),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FleaberPrimaryButton(
          label: 'Bloquear',
          height: 40,
          onPressed: () => Navigator.pop(ctx, true),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    await SupaFlow.client.from('user_blocks').upsert({
      'blocker_id': currentUserUid,
      'blocked_id': targetId,
    });
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Utilizador bloqueado.')),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível bloquear: $e')),
      );
    }
  }
}

Future<void> _unblock(BuildContext context, String targetId) async {
  try {
    await SupaFlow.client
        .from('user_blocks')
        .delete()
        .eq('blocker_id', currentUserUid)
        .eq('blocked_id', targetId);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Utilizador desbloqueado.')),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível desbloquear: $e')),
      );
    }
  }
}

Future<void> _confirmReport(BuildContext context, String targetId) async {
  final reasonCtrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Denunciar', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Descreve o motivo. A equipa Fleaber analisa a denúncia.',
            style: GoogleFonts.inter(height: 1.4),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: reasonCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: 'Motivo (obrigatório)',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FleaberPrimaryButton(
          label: 'Enviar',
          height: 40,
          onPressed: () => Navigator.pop(ctx, true),
        ),
      ],
    ),
  );
  final reason = reasonCtrl.text.trim();
  reasonCtrl.dispose();
  if (ok != true || !context.mounted) return;
  if (reason.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Indica um motivo para denunciar.')),
    );
    return;
  }
  try {
    await SupaFlow.client.from('user_reports').insert({
      'reporter_id': currentUserUid,
      'reported_id': targetId,
      'reason': reason,
    });
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Denúncia enviada. Obrigado.')),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível denunciar: $e')),
      );
    }
  }
}
