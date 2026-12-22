fx_version "cerulean"
game "gta5"
lua54 "yes"
use_experimental_fxv2_oal "yes"

version 'v1.4.0'
author "JG Scripts"

client_scripts {
  "framework/main.lua",
  "framework/cl-functions.lua",
  "locales/*.lua",
  "client/cl-main.lua",
  "client/cl-cruise-control.lua",
  "client/cl-indicators.lua",
  "client/cl-nearest-postal.lua",
  "client/cl-ped.lua",
  "client/cl-radar.lua",
  "client/cl-seatbelt.lua",
  "client/cl-settings.lua",
  "client/cl-trains.lua",
  "client/cl-vehicle-controls.lua",
  "client/cl-vehicle.lua",
  "client/cl-weapons.lua",
}

server_scripts {
  "framework/sv-functions.lua",
  "server/*.lua"
}

shared_scripts {
  "@ox_lib/init.lua",
  "config/config.lua",
  "config/config.data.lua"
}

dependencies {
  "ox_lib",
  "es_extended"
}

ui_page "web/dist/index.html"

files {
  "web/dist/index.html",
  "web/dist/**/*",
  "data/**/*",
  "server-logo.png"
}

escrow_ignore {
  "framework/**/*",
  "data/**/*",
  "config/**/*",
  "locales/**/*",
  "client/cl-nearest-postal.lua",
  "client/cl-seatbelt.lua"
}
dependency '/assetpacks'