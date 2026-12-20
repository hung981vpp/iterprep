// Run the vendored upstream component assertions in the existing Admin CI job.
import '../../packages/kite_ui/test/input_test.dart' as inputs;
import '../../packages/kite_ui/test/stat_grid_test.dart' as stats;

void main() {
  inputs.main();
  stats.main();
}
