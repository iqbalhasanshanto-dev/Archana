import 'dart:math';

/// Strength tiers matching Security Center & Generator indicators.
enum PasswordStrength {
  weak,
  fair,
  strong,
  veryStrong,
}

/// Evaluation result for a candidate password or passphrase.
final class PasswordStrengthResult {
  const PasswordStrengthResult({
    required this.strength,
    required this.score,
    required this.entropyBits,
    required this.label,
  });

  final PasswordStrength strength;
  final int score;
  final double entropyBits;
  final String label;
}

/// Configuration for random password generation.
final class PasswordOptions {
  const PasswordOptions({
    this.length = 20,
    this.includeUppercase = true,
    this.includeLowercase = true,
    this.includeDigits = true,
    this.includeSymbols = true,
    this.excludeAmbiguous = false,
  });

  final int length;
  final bool includeUppercase;
  final bool includeLowercase;
  final bool includeDigits;
  final bool includeSymbols;
  final bool excludeAmbiguous;
}

/// Configuration for diceware-style passphrase generation.
final class PassphraseOptions {
  const PassphraseOptions({
    this.wordCount = 5,
    this.separator = '-',
    this.capitalize = false,
    this.includeNumber = false,
  });

  final int wordCount;
  final String separator;
  final bool capitalize;
  final bool includeNumber;
}

/// CSPRNG-backed password/passphrase generator and entropy evaluator.
final class PasswordGenerator {
  PasswordGenerator({Random? secureRandom})
      : _random = secureRandom ?? Random.secure();

  static const String _upper = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const String _lower = 'abcdefghijklmnopqrstuvwxyz';
  static const String _digits = '0123456789';
  static const String _symbols = r'!@#$%^&*()-_=+[]{}|;:,.<>?/';
  static const String _ambiguous = '0Oo1lI';

  final Random _random;

  /// Generates a random password honoring [options] and guaranteeing at least
  /// one character from each enabled set when length permits.
  String generatePassword([PasswordOptions options = const PasswordOptions()]) {
    if (options.length < 4 || options.length > 128) {
      throw RangeError.range(options.length, 4, 128, 'length');
    }

    final pools = <String>[];
    String filter(String s) => options.excludeAmbiguous
        ? s.split('').where((c) => !_ambiguous.contains(c)).join()
        : s;

    if (options.includeUppercase) pools.add(filter(_upper));
    if (options.includeLowercase) pools.add(filter(_lower));
    if (options.includeDigits) pools.add(filter(_digits));
    if (options.includeSymbols) pools.add(filter(_symbols));

    final nonEmptyPools = pools.where((p) => p.isNotEmpty).toList();
    if (nonEmptyPools.isEmpty) {
      throw ArgumentError('At least one character set must be enabled.');
    }

    final combined = nonEmptyPools.join();
    final chars = <String>[];

    if (options.length >= nonEmptyPools.length) {
      for (final pool in nonEmptyPools) {
        chars.add(pool[_random.nextInt(pool.length)]);
      }
    }

    while (chars.length < options.length) {
      chars.add(combined[_random.nextInt(combined.length)]);
    }

    // Fisher-Yates shuffle using CSPRNG
    for (var i = chars.length - 1; i > 0; i--) {
      final j = _random.nextInt(i + 1);
      final tmp = chars[i];
      chars[i] = chars[j];
      chars[j] = tmp;
    }

    return chars.join();
  }

  /// Generates a random passphrase from the built-in wordlist.
  String generatePassphrase([
    PassphraseOptions options = const PassphraseOptions(),
  ]) {
    if (options.wordCount < 3 || options.wordCount > 16) {
      throw RangeError.range(options.wordCount, 3, 16, 'wordCount');
    }

    final words = List<String>.generate(options.wordCount, (_) {
      final word = _wordlist[_random.nextInt(_wordlist.length)];
      if (!options.capitalize || word.isEmpty) return word;
      return '${word[0].toUpperCase()}${word.substring(1)}';
    });

    if (options.includeNumber) {
      final idx = _random.nextInt(words.length);
      words[idx] = '${words[idx]}${_random.nextInt(10)}';
    }

    return words.join(options.separator);
  }

  /// Evaluates password strength and entropy bits.
  PasswordStrengthResult evaluateStrength(String password) {
    if (password.isEmpty) {
      return const PasswordStrengthResult(
        strength: PasswordStrength.weak,
        score: 0,
        entropyBits: 0,
        label: 'WEAK',
      );
    }

    var pool = 0;
    if (RegExp(r'[a-z]').hasMatch(password)) pool += 26;
    if (RegExp(r'[A-Z]').hasMatch(password)) pool += 26;
    if (RegExp(r'[0-9]').hasMatch(password)) pool += 10;
    if (RegExp(r'[^a-zA-Z0-9]').hasMatch(password)) pool += 32;
    if (pool == 0) pool = 26;

    // Penalize heavy character repetition
    final uniqueChars = password.split('').toSet().length;
    final uniquenessRatio = uniqueChars / password.length;
    final rawBits = password.length * (log(pool) / ln2);
    final effectiveBits = rawBits * (0.5 + 0.5 * uniquenessRatio);

    if (password.length < 12 || effectiveBits < 45) {
      final score = (effectiveBits * 1.1).round().clamp(5, 44);
      return PasswordStrengthResult(
        strength: PasswordStrength.weak,
        score: score,
        entropyBits: effectiveBits,
        label: 'WEAK',
      );
    }
    if (effectiveBits < 65) {
      final score = (45 + ((effectiveBits - 45) / 20) * 24).round().clamp(45, 69);
      return PasswordStrengthResult(
        strength: PasswordStrength.fair,
        score: score,
        entropyBits: effectiveBits,
        label: 'FAIR',
      );
    }
    if (effectiveBits < 90) {
      final score = (70 + ((effectiveBits - 65) / 25) * 19).round().clamp(70, 89);
      return PasswordStrengthResult(
        strength: PasswordStrength.strong,
        score: score,
        entropyBits: effectiveBits,
        label: 'STRONG',
      );
    }

    final score = (90 + ((effectiveBits - 90) / 40) * 10).round().clamp(90, 100);
    return PasswordStrengthResult(
      strength: PasswordStrength.veryStrong,
      score: score,
      entropyBits: effectiveBits,
      label: 'EXCELLENT',
    );
  }

  /// Curated 256-word diceware-style vocabulary (8 bits entropy per word).
  static const List<String> _wordlist = <String>[
    'acorn', 'admiral', 'alpine', 'amber', 'anchor', 'angel', 'antler', 'anvil',
    'apricot', 'arcade', 'archer', 'arctic', 'armor', 'arrow', 'ash', 'aspen',
    'atlas', 'atom', 'aurora', 'autumn', 'avocado', 'axiom', 'azure', 'badge',
    'bamboo', 'banjo', 'banner', 'banyan', 'basalt', 'beacon', 'beaver', 'belfry',
    'berry', 'birch', 'bison', 'blazer', 'blizzard', 'blossom', 'bobcat', 'bolt',
    'bonfire', 'boulder', 'bounty', 'branch', 'brass', 'breeze', 'bridge', 'bronze',
    'brook', 'buckle', 'buffalo', 'bugle', 'cactus', 'cairn', 'caliber', 'camber',
    'camel', 'camera', 'canary', 'candle', 'canyon', 'canvas', 'capri', 'carbon',
    'cardinal', 'cargo', 'caribou', 'cascade', 'castle', 'cedar', 'cellar', 'chalk',
    'chariot', 'cherry', 'chestnut', 'chime', 'cider', 'cinder', 'cipher', 'citadel',
    'citron', 'clarity', 'cliff', 'clover', 'cobalt', 'cobble', 'comet', 'compass',
    'condor', 'conifer', 'copper', 'coral', 'cornet', 'cosmos', 'cougar', 'crater',
    'creek', 'crest', 'crimson', 'crocus', 'crown', 'crystal', 'current', 'cypress',
    'dagger', 'daisy', 'dawn', 'delta', 'desert', 'diamond', 'dinghy', 'dolphin',
    'domino', 'dragon', 'drift', 'drizzle', 'drumlin', 'dune', 'dynamo', 'eagle',
    'eclipse', 'elder', 'ember', 'emerald', 'enclave', 'engine', 'equinox', 'ermine',
    'estate', 'ether', 'falcon', 'fathom', 'feather', 'fennel', 'fern', 'ferry',
    'fiddle', 'fjord', 'flannel', 'flint', 'flora', 'flute', 'forest', 'forge',
    'fossil', 'fountain', 'foxglove', 'frost', 'gable', 'galaxy', 'galleon', 'garnet',
    'geyser', 'glacier', 'glade', 'glider', 'granite', 'gravel', 'griffin', 'grove',
    'harbor', 'harvest', 'haven', 'hawk', 'hazel', 'heather', 'helmet', 'hemlock',
    'herald', 'heron', 'hickory', 'horizon', 'hornet', 'husky', 'iceberg', 'indigo',
    'ingot', 'island', 'ivory', 'jackal', 'jade', 'jaguar', 'jasper', 'javelin',
    'juniper', 'kestrel', 'kettle', 'keynote', 'kingdom', 'kite', 'knight', 'lagoon',
    'lantern', 'larch', 'lark', 'laser', 'laurel', 'lava', 'legend', 'lemon',
    'lichen', 'lilac', 'linden', 'lizard', 'locket', 'locust', 'lodge', 'lotus',
    'lumber', 'lunar', 'lynx', 'magnet', 'magpie', 'mahogany', 'mallet', 'mammoth',
    'mango', 'mantle', 'maple', 'marble', 'margin', 'marigold', 'marina', 'marmot',
    'marshal', 'meadow', 'mercury', 'meridian', 'mesa', 'meteor', 'mica', 'mill',
    'mimosa', 'mirage', 'mitten', 'monarch', 'monolith', 'monsoon', 'mooring', 'mosaic',
    'moss', 'mountain', 'mulberry', 'mustang', 'myrtle', 'narwhal', 'nebula', 'nectar',
  ];
}
