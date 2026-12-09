import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/admin_api.dart';
import '../content_providers.dart';
import '../domain/content_models.dart';

class CommandState {
  const CommandState({this.busy = false, this.error});
  final bool busy;
  final String? error;
}

final contentCommandsProvider =
    NotifierProvider.autoDispose<ContentCommands, CommandState>(
      ContentCommands.new,
    );

class ContentCommands extends Notifier<CommandState> {
  @override
  CommandState build() {
    ref.watch(contentRepositoryProvider);
    return const CommandState();
  }

  Future<T?> _run<T>(Future<T> Function(ContentRepository) action) async {
    if (state.busy) return null;
    final repository = ref.read(contentRepositoryProvider);
    state = const CommandState(busy: true);
    try {
      final result = await action(repository);
      if (!ref.mounted ||
          !identical(repository, ref.read(contentRepositoryProvider))) {
        return null;
      }
      state = const CommandState();
      return result;
    } catch (e) {
      if (ref.mounted &&
          identical(repository, ref.read(contentRepositoryProvider))) {
        state = CommandState(
          error: e is ApiFailure
              ? e.message
              : 'Chưa lưu được thay đổi. Vui lòng thử lại.',
        );
      }
      return null;
    }
  }

  Future<CatalogItem?> saveCatalog(
    CatalogKind kind, {
    String? id,
    required String code,
    required String name,
    String? description,
    List<String> misconceptions = const [],
    bool active = true,
  }) async {
    final result = await _run(
      (r) => r.saveCatalog(
        kind,
        id: id,
        code: code,
        name: name,
        description: description,
        misconceptions: misconceptions,
        active: active,
      ),
    );
    if (result != null) ref.invalidate(catalogProvider(kind));
    return result;
  }

  Future<ContentFramework?> create(
    String role,
    String level,
    String technology,
    List<SkillTarget> skills,
  ) async {
    final result = await _run(
      (r) => r.createFramework(role, level, technology, skills),
    );
    if (result != null) ref.invalidate(frameworksProvider);
    return result;
  }

  Future<ContentFramework?> update(
    ContentFramework frame,
    List<SkillTarget> skills,
  ) async {
    final result = await _run((r) => r.updateSkills(frame, skills));
    if (result != null) _reload(frame.id);
    return result;
  }

  Future<ContentFramework?> clone(ContentFramework frame) async {
    final result = await _run((r) => r.clone(frame));
    if (result != null) ref.invalidate(frameworksProvider);
    return result;
  }

  Future<bool> delete(ContentFramework frame) async {
    final result = await _run((r) async {
      await r.delete(frame);
      return true;
    });
    if (result == true) ref.invalidate(frameworksProvider);
    return result ?? false;
  }

  Future<ContentFramework?> publish(ContentFramework frame, String note) async {
    final result = await _run((r) => r.publish(frame, note));
    if (result != null) _reload(frame.id);
    return result;
  }

  Future<ContentFramework?> retire(ContentFramework frame) async {
    final result = await _run((r) => r.retire(frame));
    if (result != null) _reload(frame.id);
    return result;
  }

  void _reload(String id) {
    ref.invalidate(frameworksProvider);
    ref.invalidate(frameworkProvider(id));
    ref.invalidate(publicationProvider(id));
  }
}
