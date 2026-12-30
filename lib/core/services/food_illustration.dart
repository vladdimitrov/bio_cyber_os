/// Illustrations are deliberately matched only to unbranded, generic foods.
/// Never use substring matches: "apple juice" is not a whole apple.
int? foodIllustrationIndex({
  required Object? name,
  Object? barcode,
  Object? brand,
}) {
  if ((barcode?.toString().trim() ?? '').isNotEmpty ||
      (brand?.toString().trim() ?? '').isNotEmpty) {
    return null;
  }
  final key = (name?.toString() ?? '').trim().toLowerCase().replaceAll(
    RegExp(r'\s+'),
    ' ',
  );
  const foods = <int, List<String>>{
    0: ['apple', 'apples', 'red apple', 'ябълка', 'ябълки', 'червена ябълка'],
    1: ['banana', 'bananas', 'банан', 'банани'],
    2: ['blueberry', 'blueberries', 'боровинка', 'боровинки'],
    3: ['avocado', 'авокадо'],
    4: ['broccoli', 'броколи'],
    5: ['tomato', 'tomatoes', 'домат', 'домати'],
    6: ['carrot', 'carrots', 'морков', 'моркови'],
    7: ['cucumber', 'cucumbers', 'краставица', 'краставици'],
    8: ['oats', 'rolled oats', 'овесени ядки', 'овесени люспи'],
    9: [
      'rice',
      'white rice',
      'ориз',
      'бял ориз',
      'cooked white rice',
      'plain cooked rice',
      'варен ориз',
      'сварен ориз',
      'сварен бял ориз',
    ],
    10: ['egg', 'eggs', 'яйце', 'яйца', 'кокоше яйце'],
    11: [
      'chicken breast',
      'пилешки гърди',
      'пилешко филе',
      'grilled chicken breast',
      'пилешки гърди на скара',
      'печено пилешко филе',
    ],
    12: ['salmon', 'salmon fillet', 'сьомга', 'филе от сьомга'],
    13: [
      'yogurt',
      'yoghurt',
      'plain yogurt',
      'plain yoghurt',
      'unsweetened yogurt',
      'кисело мляко',
      'натурално кисело мляко',
    ],
    14: ['walnut', 'walnuts', 'орех', 'орехи', 'орехови ядки'],
    15: [
      'chickpeas',
      'нахут',
      'cooked chickpeas',
      'boiled chickpeas',
      'варен нахут',
      'сварен нахут',
    ],
    16: ['orange', 'oranges', 'портокал', 'портокали'],
    17: ['strawberry', 'strawberries', 'ягода', 'ягоди'],
    18: ['kiwi', 'kiwifruit', 'киви'],
    19: ['red grapes', 'grapes', 'грозде', 'червено грозде'],
    20: ['potato', 'potatoes', 'картоф', 'картофи'],
    21: ['spinach', 'спанак'],
    22: ['red bell pepper', 'red peppers', 'червена чушка', 'червени чушки'],
    23: ['zucchini', 'courgette', 'тиквичка', 'тиквички'],
    24: [
      'grilled beef steak',
      'beef steak',
      'телешка пържола',
      'говежда пържола',
    ],
    25: [
      'turkey breast',
      'пуешки гърди',
      'пуешко филе',
      'roasted turkey breast',
      'печено пуешко филе',
      'печени пуешки гърди',
    ],
    26: [
      'lentils',
      'леща',
      'cooked lentils',
      'boiled lentils',
      'варена леща',
      'сварена леща',
    ],
    27: [
      'black beans',
      'черен боб',
      'cooked black beans',
      'boiled black beans',
      'сварен черен боб',
      'варен черен боб',
    ],
    28: [
      'buckwheat',
      'елда',
      'cooked buckwheat',
      'boiled buckwheat',
      'варена елда',
      'сварена елда',
    ],
    29: [
      'quinoa',
      'киноа',
      'cooked quinoa',
      'boiled quinoa',
      'варена киноа',
      'сварена киноа',
    ],
    30: ['almonds', 'almond', 'бадеми', 'бадем'],
    31: [
      'olive oil',
      'extra virgin olive oil',
      'зехтин',
      'зехтин екстра върджин',
    ],
  };
  for (final entry in foods.entries) {
    if (entry.value.contains(key)) return entry.key;
  }
  return null;
}
