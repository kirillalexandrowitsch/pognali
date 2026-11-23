# Pognali

A local chess assistant for Apple Silicon and macOS 14 or later. The white panel shows the move Stockfish 19 recommends and its expected continuation. Two black squares mark the move on the board.

## Getting started

1. Open **Pognali.app**. A local build puts it in the **dist** directory.
2. Click **Allow** and grant the app screen recording permission in macOS settings. If macOS asks you to restart the app, close and reopen it.
3. Start a practice game against a bot on Chess.com from the initial position. Use the green board and standard Neo pieces. Keep the entire board visible on a built-in or connected display.
4. Turn on **Auto analysis**. Analysis starts when the app finds the board. A new recommendation appears automatically on your turn.

The panel stays above other windows, including in full-screen Spaces. In the **⋯** menu, you can show the evaluation, change the panel transparency, select the board area, or resume automatic detection. If you start partway through a game and the visible position cannot be recovered from tracked moves, paste its full FEN string from the clipboard. The app checks that the FEN pieces match the board before analyzing.

Screen capture, image processing, and Stockfish run locally on your Mac. Use hints in bot practice and other modes where the platform permits engine assistance.

## Build

Install Xcode or compatible Xcode Command Line Tools with Swift 5.10 or later.

    ./scripts/build-app.sh
    open dist/Pognali.app

The script downloads the official Stockfish 19 release, verifies its SHA-256 checksum, and builds a locally signed bundle for Apple Silicon. The app includes Stockfish's license and a link to the corresponding source in **Contents/Resources/Stockfish**.

## Tests

    swift test
    POGNALI_TEST_STOCKFISH="$PWD/dist/Pognali.app/Contents/Helpers/stockfish" swift test

The first command tests board geometry, move rules, and parsing engine output. The second also confirms that Stockfish starts analysis for a new position and discards results from an interrupted search.
