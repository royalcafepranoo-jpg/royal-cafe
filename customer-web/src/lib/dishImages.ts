/**
 * Dish photography for Royal Cafe and Restaurant.
 *
 * Photos are openly licensed images on Wikimedia Commons (authors and
 * licences: docs/image-credits.md), loaded through Commons' Special:FilePath
 * endpoint, which redirects to a resized copy.
 *
 * The backend stores these URLs on each dish. This file covers dishes the
 * owner adds later without uploading a photo: a keyword rule picks a fitting
 * photo, and anything unmatched shows the Royal logo tile.
 */

const COMMONS = "https://commons.wikimedia.org/wiki/Special:FilePath/";

export function commonsPhoto(fileName: string, width = 960): string {
  return `${COMMONS}${encodeURIComponent(fileName)}?width=${width}`;
}

export const PHOTOS = {
  margherita: commonsPhoto("Pizza_Margherita_stu_spivack.jpg"),
  vegPizza: commonsPhoto("FarmhousePizza_Monopoly_Mumbai.jpg"),
  paneerPizza: commonsPhoto("Paneer_Pizza_2.jpg"),
  chickenPizza: commonsPhoto("Tandoori_Chicken_Pizza.jpg"),
  garlicBread: commonsPhoto("Cheese_Garlic_Bread.jpg"),
  taco: commonsPhoto("Vegetarian_tacos_at_Cabuche.jpg"),
  redPasta: commonsPhoto("A_plate_of_red_sauce_pasta.jpg"),
  whitePasta: commonsPhoto("White_Sauce_Pasta_at_a_restaurant_in_Kolkata,_India.jpg"),
  fries: commonsPhoto("Peri_peri_fries.jpg"),
  quesadilla: commonsPhoto("Quesadillas1.jpg"),
  cappuccino: commonsPhoto("Cappuccino_at_Sightglass_Coffee.jpg"),
  coldCoffee: commonsPhoto("Cold_coffee_filled_with_ice_cream.jpg"),
  shake: commonsPhoto("Chocolate_milkshake.jpg"),
  mojito: commonsPhoto("Mojito_glass.jpg"),
  chocoLava: commonsPhoto("Choco_Lava_Cake_with_Vanilla_Ice_Cream.jpg"),
  iceCream: commonsPhoto("Bowl_~_Ice_cream.jpg"),
  hero: commonsPhoto("Neapolitan_pizza.jpg", 1280),
} as const;

export const HERO_PHOTO = PHOTOS.hero;
export const LOGO_IMAGE = "/images/royal-logo.jpg";

/** Order matters: the first matching rule wins. */
const KEYWORD_RULES: Array<[RegExp, string]> = [
  [/margherita/i, PHOTOS.margherita],
  [/garlic bread|bread stick|breadstick/i, PHOTOS.garlicBread],
  [/chicken.*pizza|pizza.*chicken|lababdar/i, PHOTOS.chickenPizza],
  [/paneer.*pizza|royal paneer|lovers bite/i, PHOTOS.paneerPizza],
  [/pizza/i, PHOTOS.vegPizza],
  [/white sauce|alfredo/i, PHOTOS.whitePasta],
  [/pasta|penne|spaghetti/i, PHOTOS.redPasta],
  [/taco/i, PHOTOS.taco],
  [/fries/i, PHOTOS.fries],
  [/quesadilla/i, PHOTOS.quesadilla],
  [/cappuccino|latte|espresso/i, PHOTOS.cappuccino],
  [/cold coffee/i, PHOTOS.coldCoffee],
  [/shake/i, PHOTOS.shake],
  [/mojito|mocktail/i, PHOTOS.mojito],
  [/lava|fondant/i, PHOTOS.chocoLava],
  [/ice ?cream/i, PHOTOS.iceCream],
];

function isPlaceholder(url: string | null | undefined): boolean {
  return !url || /^\/images\/(dish-[\w-]+|hero-dining|brand-mark)\.svg$/.test(url);
}

export function photoForDishName(name: string): string | null {
  for (const [pattern, photo] of KEYWORD_RULES) {
    if (pattern.test(name)) return photo;
  }
  return null;
}

/** Stored image if real; else a matching photo; else null (logo tile). */
export function pickDishImage(name: string, storedUrl: string | null | undefined): string | null {
  if (!isPlaceholder(storedUrl)) return storedUrl ?? null;
  return photoForDishName(name);
}

export function pickBannerImage(storedUrl: string | null | undefined): string {
  return isPlaceholder(storedUrl) ? HERO_PHOTO : (storedUrl as string);
}

export function pickLogoImage(storedUrl: string | null | undefined): string {
  return isPlaceholder(storedUrl) ? LOGO_IMAGE : (storedUrl as string);
}
