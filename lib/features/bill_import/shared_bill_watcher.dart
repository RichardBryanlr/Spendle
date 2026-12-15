import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../update/update_checker.dart';
import 'bill_import_screen.dart';
import 'shared_file.dart';

/// Abre a importação da fatura quando um arquivo chega pelo "Compartilhar"
/// ou "Abrir com" do Android, com o app fechado ou já aberto. Não desenha
/// nada.
class SharedBillWatcher extends ConsumerStatefulWidget {
  const SharedBillWatcher({super.key});

  @override
  ConsumerState<SharedBillWatcher> createState() => _SharedBillWatcherState();
}

class _SharedBillWatcherState extends ConsumerState<SharedBillWatcher> {
  StreamSubscription<PickedFile>? _sub;

  @override
  void initState() {
    super.initState();
    final bridge = ref.read(sharedFileBridgeProvider);
    if (!bridge.supported) return;
    _sub = bridge.incoming.listen(_show);
    // O arquivo que abriu o app. A tela espera o Navigator existir.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final file = await bridge.take();
      if (file != null && mounted) _show(file);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _show(PickedFile file) {
    // Fica fora das telas (acima do Navigator do app), como a faixa das
    // notificações.
    updateNavigatorKey.currentState?.push(
      MaterialPageRoute(builder: (_) => BillImportScreen(file: file)),
    );
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
