# Downloads the Royal Cafe menu photos from Wikimedia Commons into
# backend\app\static\dishes so the website and owner app use local copies.
# Safe to run again: files already downloaded are skipped.
# Credits and licences: docs\image-credits.md

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$dest = Join-Path $PSScriptRoot '..\backend\app\static\dishes'
New-Item -ItemType Directory -Force -Path $dest | Out-Null
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$photos = @(
    @('https://commons.wikimedia.org/wiki/Special:FilePath/02_Vegetarian_Taco_-_California_Taqueria.jpg?width=960', '02-vegetarian-taco-california-taqueria.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/2021-02-23_20_19_40_Garlic_breadsticks_at_the_Olive_Garden_in_Fair_Lakes%2C_Fairfax_County%2C_Virginia.jpg?width=960', '2021-02-23-20-19-40-garlic-breadsticks-at-the-olive-garden-i.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/A_plate_of_red_sauce_pasta.jpg?width=960', 'a-plate-of-red-sauce-pasta.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Banana_Milkshake.jpg?width=960', 'banana-milkshake.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Blue_Lagoon_at_the_Mandarin_Oriental%2C_Washington_DC.jpg?width=960', 'blue-lagoon-at-the-mandarin-oriental-washington-dc.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Blueberry_Milkshake.jpg?width=960', 'blueberry-milkshake.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Bowl_~_Ice_cream.jpg?width=960', 'bowl-ice-cream.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Cappuccino_at_Sightglass_Coffee.jpg?width=960', 'cappuccino-at-sightglass-coffee.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Cheese_Fries.jpg?width=960', 'cheese-fries.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Cheese_Garlic_Bread.jpg?width=960', 'cheese-garlic-bread.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Chicken_tandoori_pizza._Amazing..jpg?width=960', 'chicken-tandoori-pizza-amazing.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Chicken_tikka_pizza_with_mint_drizzle.jpg?width=960', 'chicken-tikka-pizza-with-mint-drizzle.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Choco_Lava_Cake_with_Vanilla_Ice_Cream.jpg?width=960', 'choco-lava-cake-with-vanilla-ice-cream.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Chocolate_milkshake.jpg?width=960', 'chocolate-milkshake.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Cold_coffee_filled_with_ice_cream.jpg?width=960', 'cold-coffee-filled-with-ice-cream.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Drinks_-_Virgin_Mojito%2C_Orange_Juice.jpg?width=960', 'drinks-virgin-mojito-orange-juice.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Farmhouse_Pizza-Domino%27s-Ahmedabad-Gujarat-202013-1.jpg?width=960', 'farmhouse-pizza-domino-s-ahmedabad-gujarat-202013-1.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/FarmhousePizza_Monopoly_Mumbai.jpg?width=960', 'farmhousepizza-monopoly-mumbai.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Garlic_bread_with_cheese.jpg?width=960', 'garlic-bread-with-cheese.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Garlic_stuffed_bread.jpg?width=960', 'garlic-stuffed-bread.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Green_Apple_Mojito.jpg?width=960', 'green-apple-mojito.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Indian-style_pizza_%281%29.jpg?width=960', 'indian-style-pizza-1.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Kitkat_thick_shake.jpg?width=960', 'kitkat-thick-shake.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Malai_Paneer_Pizza_from_India.jpg?width=960', 'malai-paneer-pizza-from-india.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Mango_milkshake.jpg?width=960', 'mango-milkshake.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Mojito_glass.jpg?width=960', 'mojito-glass.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Neapolitan_pizza.jpg?width=1280', 'neapolitan-pizza.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Oreo_milkshake_-_Creperie_Doux_Sourire_2025-05-03.jpg?width=960', 'oreo-milkshake-creperie-doux-sourire-2025-05-03.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Paneer_Pizza_2.jpg?width=960', 'paneer-pizza-2.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Paneer_Tikka_Pizza.jpg?width=960', 'paneer-tikka-pizza.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Peri_peri_fries.jpg?width=960', 'peri-peri-fries.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Pizza_Margherita_stu_spivack.jpg?width=960', 'pizza-margherita-stu-spivack.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Pizza_Tikka.JPG?width=960', 'pizza-tikka.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Pizza_food.jpg?width=960', 'pizza-food.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Pizza_with_green_olives%2C_red_onions_and_mushrooms.jpg?width=960', 'pizza-with-green-olives-red-onions-and-mushrooms.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Pizza_with_tomato%2C_sun-dried_tomato_and_onion.jpg?width=960', 'pizza-with-tomato-sun-dried-tomato-and-onion.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Quesadillas1.jpg?width=960', 'quesadillas1.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Red_sauce_pasta.jpg?width=960', 'red-sauce-pasta.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Strawberry_milk_shake_%28cropped%29.jpg?width=960', 'strawberry-milk-shake-cropped.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Supreme_pizza.jpg?width=960', 'supreme-pizza.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Sweet_corn_pizza.jpg?width=960', 'sweet-corn-pizza.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Taco_de_portobello.jpg?width=960', 'taco-de-portobello.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Tandoori_Chicken_Pizza.jpg?width=960', 'tandoori-chicken-pizza.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Vanilla_milkshake_at_Lunchbox_Laboratories.jpg?width=960', 'vanilla-milkshake-at-lunchbox-laboratories.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/Vegetarian_tacos_at_Cabuche.jpg?width=960', 'vegetarian-tacos-at-cabuche.jpg'),
    @('https://commons.wikimedia.org/wiki/Special:FilePath/White_Sauce_Pasta_at_a_restaurant_in_Kolkata%2C_India.jpg?width=960', 'white-sauce-pasta-at-a-restaurant-in-kolkata-india.jpg')
)

$ua = 'RoyalCafeMenu/1.0 (restaurant website setup script)'
$ok = 0; $skipped = 0; $failed = @()
foreach ($p in $photos) {
    $target = Join-Path $dest $p[1]
    if ((Test-Path $target) -and ((Get-Item $target).Length -gt 1000)) { $skipped++; continue }
    try {
        Invoke-WebRequest -Uri $p[0] -OutFile $target -UserAgent $ua -UseBasicParsing -TimeoutSec 60
        $ok++
        Write-Host ("  downloaded {0}" -f $p[1])
    } catch {
        $failed += $p[1]
        Write-Host ("  FAILED {0}: {1}" -f $p[1], $_.Exception.Message) -ForegroundColor Yellow
    }
    Start-Sleep -Milliseconds 300
}
Write-Host ("Menu photos: {0} downloaded, {1} already present, {2} failed." -f $ok, $skipped, $failed.Count)
if ($failed.Count -gt 0) { exit 1 }
