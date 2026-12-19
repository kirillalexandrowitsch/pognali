# Pognali

A local chess assistant for Apple Silicon and macOS 14 or later. The white panel shows the move Stockfish 19 recommends and its expected continuation. Black squares or a translucent orange arrow mark the move on the board.

## Getting started

1. Open **Pognali.app**. A local build puts it in the **dist** directory.
2. If prompted, click **Choose window**, select the browser window in the macOS picker, and confirm. Access lasts until capture ends. For macOS 14–15.1, use the system screen recording permission.
3. Open a Chess.com analysis board, broadcast, or practice game against a bot. Use the green board and standard Neo pieces. Keep the entire board visible on a built-in or connected display.
4. Turn on **Auto analysis**. The recommendation updates for the side to move, including when you start the assistant partway through a game.

The panel stays above other windows, including in full-screen Spaces. In Settings, use **Hint style** to switch between squares and arrows. Squares are the default. With **Show evaluation** enabled, the bar uses Stockfish 20 regardless of the hint level. It labels the previous score as **Last evaluation** until the new score arrives. Below level 20 a separate Stockfish process evaluates the position while the selected level chooses the hint. Positive scores favor White and negative scores favor Black. You can also change the panel transparency, select the board area, or resume automatic detection.

Pognali keeps its panel, board hints, and board area selector visible on your display while hiding them from macOS screenshots and screen recordings. Capture behavior can vary with the macOS version and recording software.

The **Stockfish** button selects a native Stockfish 19 skill level from **Stockfish 0** to **Stockfish 20**. The app remembers your choice and recalculates the hint for the current position when you change it. The default is **Stockfish 20**.

When you start partway through a game, the app reads the pieces and the last-move highlights. If the side to move is unclear, the app waits for the next recognizable move. When recovering a position from one frame, the app omits unknown castling rights. To specify the exact rights and move counters, paste the full FEN string from your clipboard. The app checks that its pieces match the board before analyzing.

The system window picker captures the selected window. If the current build already has screen recording permission, the app can also find the board automatically on connected displays. The local signature changes when the app is updated, so an enabled entry in System Settings can still belong to an earlier build.

Screen capture, image processing, and Stockfish run locally on your Mac. Use hints in bot practice and other modes where the platform permits engine assistance.

## Build

Install Xcode or compatible Xcode Command Line Tools with Swift 5.10 or later.

    ./scripts/build-app.sh
    open dist/Pognali.app

The script downloads the official Stockfish 19 release, verifies its SHA-256 checksum, extracts the arm64 slice, and packages the app for Apple Silicon with an ad hoc signature. The app includes Stockfish's license and a link to the corresponding source in **Contents/Resources/Stockfish**.

## Tests

    swift test
    POGNALI_TEST_STOCKFISH="$PWD/dist/Pognali.app/Contents/Helpers/stockfish" swift test

The first command tests board geometry, move rules, and parsing engine output. The second also confirms that Stockfish starts analysis for a new position and discards results from an interrupted search.

Recognition tests use crops of the Chess.com analysis board with the green theme and Neo pieces. The sequence skips a frame between 1. e4 and 1… e5 and ends with the same position on a flipped board at a different scale. These tests run without a browser or Chess.com account.

To profile locally, record a session in Instruments and select subsystem `io.github.kirillalexandrowitsch.pognali` and category `performance`. Signposts measure capture, recognition, and the time from the first detected position to the hint. They record timing and other technical measurements.

See [CONTRIBUTING.md](CONTRIBUTING.md) for the branch, pull request, and release workflow.
