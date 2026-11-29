// Frost: lets Firefox load chrome/userChrome.css and chrome/userContent.css
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
// dark everywhere: Firefox's own pages and websites that offer a dark mode
user_pref("ui.systemUsesDarkTheme", 1);
user_pref("layout.css.prefers-color-scheme.content-override", 0);
// glass: blur behind the address-bar dropdown and new-tab search
user_pref("layout.css.backdrop-filter.enabled", true);
// let the Frost icons and the accent colour reach SVG icons in the chrome
user_pref("svg.context-properties.content.enabled", true);
