on run argv
    set volumeName to item 1 of argv
    tell application "Finder"
        tell disk volumeName
            open
            delay 0.6
            set win to container window
            set current view of win to icon view
            set toolbar visible of win to false
            set statusbar visible of win to false
            set bounds of win to {120, 90, 800, 548}
            set opts to icon view options of win
            set arrangement of opts to not arranged
            set icon size of opts to 112
            set text size of opts to 13
            set label position of opts to bottom
            set background picture of opts to file ".background:background.tiff"
            try
                set position of item ".background" to {1050, 640}
            end try
            set position of item "MacWallPaper.app" to {174, 235}
            set position of item "Applications" to {506, 235}
            update without registering applications
            delay 1
            close win
            delay 1
            open
            delay 1
            set win to container window
            set bounds of win to {120, 90, 800, 548}
            try
                set position of item ".background" to {1050, 640}
            end try
            set position of item "MacWallPaper.app" to {174, 235}
            set position of item "Applications" to {506, 235}
            delay 1
            close win
        end tell
    end tell
end run
