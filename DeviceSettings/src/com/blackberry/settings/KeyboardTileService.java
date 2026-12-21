/*
 * Copyright (C) 2026 The LineageOS Project
 * SPDX-License-Identifier: Apache-2.0
 */

package com.blackberry.settings;

import android.graphics.drawable.Icon;
import android.os.SystemProperties;
import android.provider.Settings;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;

/**
 * Quick Settings tile that turns a keyboard touchpad feature on or off by flipping a "disabled"
 * system property. Init and ViewRootImpl act on the property.
 */
public abstract class KeyboardTileService extends TileService {

    /** Global setting published alongside the touchpad property for other components. */
    private static final String KEY_KEYBOARD_TOUCHPAD_ENABLED = "keyboard_touchpad_enabled";

    /** Property that is "1" while the feature is switched off. */
    abstract String getDisabledProperty();

    /** Whether flipping this tile should also publish the master touchpad setting. */
    boolean publishesTouchpadSetting() {
        return false;
    }

    @Override
    public void onStartListening() {
        updateTile();
    }

    @Override
    public void onClick() {
        boolean enable = !isEnabled();

        SystemProperties.set(getDisabledProperty(), enable ? "0" : "1");
        if (publishesTouchpadSetting()) {
            Settings.Global.putInt(
                    getContentResolver(), KEY_KEYBOARD_TOUCHPAD_ENABLED, enable ? 1 : 0);
        }
        updateTile();
    }

    private boolean isEnabled() {
        return !SystemProperties.getBoolean(getDisabledProperty(), false);
    }

    private void updateTile() {
        Tile tile = getQsTile();
        if (tile == null) {
            return;
        }
        boolean enabled = isEnabled();
        tile.setIcon(Icon.createWithResource(this, R.drawable.ic_keyboard));
        tile.setState(enabled ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE);
        tile.setSubtitle(getString(enabled ? R.string.tile_on : R.string.tile_off));
        tile.updateTile();
    }

    /** Tile for the whole keyboard touchpad. */
    public static class Touchpad extends KeyboardTileService {
        @Override
        String getDisabledProperty() {
            return "persist.vendor.touchkeypad.disabled";
        }

        @Override
        boolean publishesTouchpadSetting() {
            return true;
        }
    }

    /** Tile for keyboard swipe scrolling. */
    public static class Scrolling extends KeyboardTileService {
        @Override
        String getDisabledProperty() {
            return "persist.vendor.touchkeypad.scrolling_disabled";
        }
    }
}
