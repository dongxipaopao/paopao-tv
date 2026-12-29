# Paopao TV

A personal Apple TV client for your own playlists: M3U links and Xtream Codes accounts (live channels,
movies, series, XMLTV guide), built with SwiftUI for tvOS.

It is an independent app. It is not APL TV, is not made or endorsed by Knikt (Gero Corp.), and shares no
code with it; the television layout is modelled on the way a good TV player looks on a big screen.

## Build

Free GitHub macOS runners: the `tvos` workflow generates the Xcode project with XcodeGen, builds the tvOS
app, boots an Apple TV simulator, installs and launches it with `-demo` to capture screenshots of the four
main screens, and packages an unsigned IPA. The IPA is sealed (AES-256-GCM) before it is committed.

## Run it

Install the unsigned IPA with your own signing tool (AirSign, Sideloadly, SideTVstore), then add a playlist
in 设置. Launch with `-demo` to see the interface with sample content.
