/// Well-known Indian merchants, so their payments are categorised the first
/// time they are imported and grouped under one name in Insights.
///
/// Each merchant lists the names banks and UPI apps use for it: the brand,
/// its company name and the start of its UPI handle (for example
/// `swiggystores@axb` is shown as "Swiggystores").
class KnownMerchant {
  final String name;
  final String category;
  final List<String> aliases;

  const KnownMerchant(this.name, this.category, this.aliases);
}

class MerchantDirectory {
  MerchantDirectory._();

  /// Aliases at least this long also match the start of a word, so
  /// "zomatoorder" and "swiggystores" (from UPI handles) are recognised.
  /// Shorter aliases, like "ola" or "kfc", must be a whole word.
  static const _prefixMinLength = 5;

  /// Returns the merchant [party] belongs to, or null if it is not a known
  /// merchant. When several aliases match, the longest one wins, so
  /// "Swiggy Instamart" is Instamart (Grocery), not Swiggy (Food).
  static KnownMerchant? match(String party) {
    final words = _words(party);
    if (words.isEmpty) return null;
    final padded = ' $words ';
    final tokens = words.split(' ');
    final compact = words.replaceAll(' ', '');

    KnownMerchant? best;
    var bestLength = 0;
    for (final merchant in knownMerchants) {
      for (final alias in merchant.aliases) {
        if (alias.length <= bestLength) continue;
        if (_matches(alias, padded, tokens, compact)) {
          best = merchant;
          bestLength = alias.length;
        }
      }
    }
    return best;
  }

  static bool _matches(
    String alias,
    String padded,
    List<String> tokens,
    String compact,
  ) {
    if (padded.contains(' $alias ')) return true;
    final aliasCompact = alias.replaceAll(' ', '');
    if (aliasCompact.length < _prefixMinLength) return false;
    // "Make My Trip India" or "makemytripindia" for "makemytrip".
    if (compact.startsWith(aliasCompact)) return true;
    return !alias.contains(' ') &&
        tokens.any((token) => token.startsWith(aliasCompact));
  }

  static String _words(String text) => text
      .toLowerCase()
      .replaceAll('&', ' and ')
      .replaceAll(RegExp(r"['’`]"), '')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();
}

const _food = 'Food';
const _shopping = 'Shopping';
const _travel = 'Travel';
const _grocery = 'Grocery';

const List<KnownMerchant> knownMerchants = [
  // ---------------------------------------------------------------- Food
  KnownMerchant('Swiggy', _food, ['swiggy', 'bundl technologies']),
  KnownMerchant('Zomato', _food, ['zomato', 'eternal limited']),
  KnownMerchant('District', _food, ['district', 'zomato district']),
  KnownMerchant('Swiggy Dineout', _food, ['swiggy dineout', 'dineout']),
  KnownMerchant('EazyDiner', _food, ['eazydiner', 'eazy diner']),
  KnownMerchant('Domino\'s', _food, [
    'dominos',
    'domino',
    'jubilant foodworks',
  ]),
  KnownMerchant('Pizza Hut', _food, ['pizza hut', 'pizzahut']),
  KnownMerchant('KFC', _food, ['kfc', 'kentucky fried chicken']),
  KnownMerchant('McDonald\'s', _food, [
    'mcdonalds',
    'mcdonald',
    'hardcastle restaurants',
    'connaught plaza restaurants',
  ]),
  KnownMerchant('Burger King', _food, [
    'burger king',
    'burgerking',
    'restaurant brands asia',
  ]),
  KnownMerchant('Subway', _food, ['subway']),
  KnownMerchant('Starbucks', _food, ['starbucks', 'tata starbucks']),
  KnownMerchant('Cafe Coffee Day', _food, [
    'cafe coffee day',
    'coffee day',
    'ccd',
  ]),
  KnownMerchant('Costa Coffee', _food, ['costa coffee']),
  KnownMerchant('Chaayos', _food, ['chaayos', 'sunshine teahouse']),
  KnownMerchant('Chai Point', _food, ['chai point', 'chaipoint']),
  KnownMerchant('Third Wave Coffee', _food, ['third wave coffee', 'thirdwave']),
  KnownMerchant('Blue Tokai', _food, ['blue tokai', 'bluetokai']),
  KnownMerchant('Barista', _food, ['barista']),
  KnownMerchant('Haldiram\'s', _food, ['haldiram', 'haldirams']),
  KnownMerchant('Bikanervala', _food, ['bikanervala', 'bikanerwala']),
  KnownMerchant('Faasos', _food, ['faasos', 'rebel foods']),
  KnownMerchant('Behrouz Biryani', _food, ['behrouz']),
  KnownMerchant('Oven Story', _food, ['oven story', 'ovenstory']),
  KnownMerchant('EatSure', _food, ['eatsure']),
  KnownMerchant('Box8', _food, ['box8', 'box 8']),
  KnownMerchant('EatFit', _food, ['eatfit', 'eat fit']),
  KnownMerchant('FreshMenu', _food, ['freshmenu', 'fresh menu']),
  KnownMerchant('Wow! Momo', _food, ['wow momo', 'wowmomo']),
  KnownMerchant('Biryani Blues', _food, ['biryani blues']),
  KnownMerchant('Paradise Biryani', _food, [
    'paradise biryani',
    'paradise food court',
  ]),
  KnownMerchant('Saravana Bhavan', _food, [
    'saravana bhavan',
    'hotel saravana',
  ]),
  KnownMerchant('Adyar Ananda Bhavan', _food, ['adyar ananda bhavan', 'a2b']),
  KnownMerchant('Taco Bell', _food, ['taco bell', 'tacobell']),
  KnownMerchant('Wendy\'s', _food, ['wendys']),
  KnownMerchant('Popeyes', _food, ['popeyes']),
  KnownMerchant('Dunkin\'', _food, ['dunkin']),
  KnownMerchant('Baskin Robbins', _food, ['baskin robbins', 'baskinrobbins']),
  KnownMerchant('Naturals Ice Cream', _food, [
    'naturals ice cream',
    'natural ice cream',
  ]),
  KnownMerchant('Keventers', _food, ['keventers']),
  KnownMerchant('Theobroma', _food, ['theobroma']),
  KnownMerchant('La Pino\'z', _food, ['la pinoz', 'lapinoz']),
  KnownMerchant('Papa John\'s', _food, ['papa johns', 'papajohns']),
  KnownMerchant('Mojo Pizza', _food, ['mojo pizza']),
  KnownMerchant('California Burrito', _food, ['california burrito']),
  KnownMerchant('Mad Over Donuts', _food, ['mad over donuts']),
  KnownMerchant('Krispy Kreme', _food, ['krispy kreme']),
  KnownMerchant('Burger Singh', _food, ['burger singh']),
  KnownMerchant('Goli Vada Pav', _food, ['goli vada pav']),
  KnownMerchant('Jumboking', _food, ['jumboking', 'jumbo king']),
  KnownMerchant('Barbeque Nation', _food, [
    'barbeque nation',
    'barbeque nation hospitality',
  ]),
  KnownMerchant('Absolute Barbecues', _food, [
    'absolute barbecue',
    'absolute barbecues',
  ]),
  KnownMerchant('Mainland China', _food, [
    'mainland china',
    'speciality restaurants',
  ]),
  KnownMerchant('Hard Rock Cafe', _food, ['hard rock cafe']),
  KnownMerchant('Belgian Waffle', _food, ['belgian waffle']),
  KnownMerchant('Cream Stone', _food, ['cream stone', 'creamstone']),
  KnownMerchant('Hocco', _food, ['hocco']),
  KnownMerchant('Wow! China', _food, ['wow china']),
  KnownMerchant('Sagar Ratna', _food, ['sagar ratna']),
  KnownMerchant('Chili\'s', _food, ['chilis grill']),

  // ------------------------------------------------------------ Shopping
  KnownMerchant('Amazon', _shopping, [
    'amazon',
    'amazon seller services',
    'amazon in',
    'amzn',
  ]),
  KnownMerchant('Flipkart', _shopping, ['flipkart', 'flipkart internet']),
  KnownMerchant('Myntra', _shopping, ['myntra', 'myntra designs']),
  KnownMerchant('Ajio', _shopping, ['ajio']),
  KnownMerchant('Meesho', _shopping, ['meesho', 'fashnear technologies']),
  KnownMerchant('Nykaa', _shopping, ['nykaa', 'fsn e commerce']),
  KnownMerchant('Tata CLiQ', _shopping, ['tata cliq', 'tatacliq']),
  KnownMerchant('Snapdeal', _shopping, ['snapdeal']),
  KnownMerchant('Shopsy', _shopping, ['shopsy']),
  KnownMerchant('FirstCry', _shopping, ['firstcry', 'first cry', 'brainbees']),
  KnownMerchant('Lenskart', _shopping, ['lenskart']),
  KnownMerchant('Croma', _shopping, ['croma', 'infiniti retail']),
  KnownMerchant('Reliance Digital', _shopping, ['reliance digital']),
  KnownMerchant('Vijay Sales', _shopping, ['vijay sales']),
  KnownMerchant('IKEA', _shopping, ['ikea']),
  KnownMerchant('Pepperfry', _shopping, ['pepperfry']),
  KnownMerchant('Urban Ladder', _shopping, ['urban ladder', 'urbanladder']),
  KnownMerchant('Wakefit', _shopping, ['wakefit']),
  KnownMerchant('Zara', _shopping, ['zara india', 'inditex']),
  KnownMerchant('H&M', _shopping, ['h and m', 'hennes and mauritz']),
  KnownMerchant('Uniqlo', _shopping, ['uniqlo']),
  KnownMerchant('Westside', _shopping, ['westside', 'trent limited']),
  KnownMerchant('Zudio', _shopping, ['zudio']),
  KnownMerchant('Pantaloons', _shopping, ['pantaloons']),
  KnownMerchant('Max Fashion', _shopping, ['max fashion', 'max retail']),
  KnownMerchant('Lifestyle', _shopping, [
    'lifestyle stores',
    'lifestyle international',
  ]),
  KnownMerchant('Shoppers Stop', _shopping, ['shoppers stop', 'shoppersstop']),
  KnownMerchant('Reliance Trends', _shopping, ['reliance trends', 'trends']),
  KnownMerchant('Vishal Mega Mart', _shopping, [
    'vishal mega mart',
    'vishal megamart',
  ]),
  KnownMerchant('V-Mart', _shopping, ['v mart', 'vmart']),
  KnownMerchant('Bewakoof', _shopping, ['bewakoof']),
  KnownMerchant('The Souled Store', _shopping, ['souled store']),
  KnownMerchant('Purplle', _shopping, ['purplle']),
  KnownMerchant('Mamaearth', _shopping, ['mamaearth', 'honasa consumer']),
  KnownMerchant('Sugar Cosmetics', _shopping, ['sugar cosmetics']),
  KnownMerchant('Bata', _shopping, ['bata']),
  KnownMerchant('Puma', _shopping, ['puma']),
  KnownMerchant('Nike', _shopping, ['nike']),
  KnownMerchant('Adidas', _shopping, ['adidas']),
  KnownMerchant('Levi\'s', _shopping, ['levis', 'levi strauss']),
  KnownMerchant('Jockey', _shopping, ['jockey', 'page industries']),
  KnownMerchant('Fabindia', _shopping, ['fabindia']),
  KnownMerchant('Biba', _shopping, ['biba']),
  KnownMerchant('Manyavar', _shopping, ['manyavar', 'vedant fashions']),
  KnownMerchant('Tanishq', _shopping, ['tanishq']),
  KnownMerchant('CaratLane', _shopping, ['caratlane']),
  KnownMerchant('BlueStone', _shopping, ['bluestone']),
  KnownMerchant('Titan', _shopping, ['titan company', 'titan']),
  KnownMerchant('Fastrack', _shopping, ['fastrack']),
  KnownMerchant('Limeroad', _shopping, ['limeroad']),
  KnownMerchant('Zivame', _shopping, ['zivame']),
  KnownMerchant('Clovia', _shopping, ['clovia']),
  KnownMerchant('Hamleys', _shopping, ['hamleys']),
  KnownMerchant('Miniso', _shopping, ['miniso']),
  KnownMerchant('Home Centre', _shopping, ['home centre']),
  KnownMerchant('Boat', _shopping, ['boat lifestyle', 'imagine marketing']),

  // -------------------------------------------- Grocery (keeps quick
  // commerce apart from the food apps that run them)
  KnownMerchant('Swiggy Instamart', _grocery, [
    'swiggy instamart',
    'instamart',
  ]),
  KnownMerchant('Blinkit', _grocery, ['blinkit', 'grofers', 'blink commerce']),
  KnownMerchant('Zepto', _grocery, ['zepto', 'kiranakart']),
  KnownMerchant('BigBasket', _grocery, [
    'bigbasket',
    'big basket',
    'bbnow',
    'supermarket grocery supplies',
  ]),
  KnownMerchant('JioMart', _grocery, ['jiomart', 'jio mart']),
  KnownMerchant('DMart', _grocery, ['dmart', 'avenue supermarts']),
  KnownMerchant('Amazon Fresh', _grocery, ['amazon fresh']),
  KnownMerchant('Flipkart Minutes', _grocery, ['flipkart minutes']),
  KnownMerchant('Reliance Fresh', _grocery, [
    'reliance fresh',
    'reliance smart',
  ]),
  KnownMerchant('More', _grocery, ['more retail', 'more supermarket']),
  KnownMerchant('Spencer\'s', _grocery, ['spencers']),
  KnownMerchant('Nature\'s Basket', _grocery, ['natures basket']),
  KnownMerchant('Star Bazaar', _grocery, ['star bazaar']),
  KnownMerchant('Licious', _grocery, ['licious', 'delightful gourmet']),
  KnownMerchant('FreshToHome', _grocery, ['freshtohome', 'fresh to home']),
  KnownMerchant('Country Delight', _grocery, ['country delight']),

  // -------------------------------------------------------------- Travel
  KnownMerchant('Uber', _travel, ['uber', 'uber india', 'uberindia']),
  KnownMerchant('Ola', _travel, [
    'ola',
    'olacabs',
    'ola cabs',
    'ani technologies',
  ]),
  KnownMerchant('Rapido', _travel, ['rapido', 'roppen transportation']),
  KnownMerchant('BluSmart', _travel, ['blusmart']),
  KnownMerchant('Namma Yatri', _travel, ['namma yatri', 'nammayatri']),
  KnownMerchant('inDrive', _travel, ['indrive', 'indriver']),
  KnownMerchant('Quick Ride', _travel, ['quick ride', 'quickride']),
  KnownMerchant('Meru', _travel, ['meru cabs', 'meru']),
  KnownMerchant('Savaari', _travel, ['savaari']),
  KnownMerchant('Yulu', _travel, ['yulu']),
  KnownMerchant('Bounce', _travel, ['bounce']),
  KnownMerchant('Vogo', _travel, ['vogo']),
  KnownMerchant('Zoomcar', _travel, ['zoomcar']),
  KnownMerchant('Revv', _travel, ['revv']),
  KnownMerchant('MakeMyTrip', _travel, ['makemytrip', 'make my trip', 'mmt']),
  KnownMerchant('Goibibo', _travel, ['goibibo', 'ibibo group']),
  KnownMerchant('Cleartrip', _travel, ['cleartrip']),
  KnownMerchant('Yatra', _travel, ['yatra online', 'yatra']),
  KnownMerchant('EaseMyTrip', _travel, ['easemytrip', 'ease my trip']),
  KnownMerchant('ixigo', _travel, ['ixigo', 'le travenues']),
  KnownMerchant('redBus', _travel, ['redbus', 'red bus']),
  KnownMerchant('AbhiBus', _travel, ['abhibus']),
  KnownMerchant('IRCTC', _travel, ['irctc', 'indian railway']),
  KnownMerchant('IndiGo', _travel, ['indigo', 'interglobe aviation']),
  KnownMerchant('Air India', _travel, ['air india']),
  KnownMerchant('Air India Express', _travel, ['air india express']),
  KnownMerchant('Akasa Air', _travel, ['akasa air', 'akasa', 'snv aviation']),
  KnownMerchant('SpiceJet', _travel, ['spicejet', 'spice jet']),
  KnownMerchant('Vistara', _travel, ['vistara']),
  KnownMerchant('Alliance Air', _travel, ['alliance air']),
  KnownMerchant('OYO', _travel, ['oyo', 'oravel stays']),
  KnownMerchant('Airbnb', _travel, ['airbnb']),
  KnownMerchant('Agoda', _travel, ['agoda']),
  KnownMerchant('Booking.com', _travel, ['booking com', 'bookingcom']),
  KnownMerchant('Treebo', _travel, ['treebo']),
  KnownMerchant('FabHotels', _travel, ['fabhotels', 'fab hotels']),
  KnownMerchant('Zostel', _travel, ['zostel']),
  KnownMerchant('Thomas Cook', _travel, ['thomas cook']),
  KnownMerchant('SOTC', _travel, ['sotc']),
  KnownMerchant('Delhi Metro', _travel, ['delhi metro', 'dmrc']),
  KnownMerchant('Namma Metro', _travel, [
    'namma metro',
    'bmrcl',
    'bangalore metro',
  ]),
  KnownMerchant('Mumbai Metro', _travel, ['mumbai metro', 'mmrda', 'mmopl']),
  KnownMerchant('Hyderabad Metro', _travel, [
    'hyderabad metro',
    'l and t metro',
  ]),
  KnownMerchant('Chennai Metro', _travel, ['chennai metro', 'cmrl']),
  KnownMerchant('Kolkata Metro', _travel, ['kolkata metro']),
  KnownMerchant('Kochi Metro', _travel, ['kochi metro']),
  KnownMerchant('KSRTC', _travel, ['ksrtc']),
  KnownMerchant('MSRTC', _travel, ['msrtc']),
  KnownMerchant('TGSRTC', _travel, ['tsrtc', 'tgsrtc']),
  KnownMerchant('APSRTC', _travel, ['apsrtc']),
  KnownMerchant('UPSRTC', _travel, ['upsrtc']),
  KnownMerchant('GSRTC', _travel, ['gsrtc']),
  KnownMerchant('RSRTC', _travel, ['rsrtc']),
  KnownMerchant('FASTag', _travel, ['fastag', 'nhai']),
];
