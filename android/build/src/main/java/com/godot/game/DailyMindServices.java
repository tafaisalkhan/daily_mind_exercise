package com.godot.game;

import android.app.Activity;
import android.content.Intent;
import androidx.annotation.NonNull;
import com.google.android.play.core.appupdate.AppUpdateManagerFactory;
import com.google.android.play.core.install.model.UpdateAvailability;
import java.util.Collections;
import java.util.Set;
import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

public class DailyMindServices extends GodotPlugin {
    public DailyMindServices(Godot godot) {
        super(godot);
    }

    @NonNull
    @Override
    public String getPluginName() {
        return "DailyMindServices";
    }

    @NonNull
    @Override
    public Set<SignalInfo> getPluginSignals() {
        return Collections.singleton(new SignalInfo("app_update_available"));
    }

    @UsedByGodot
    public void check_for_update() {
        Activity activity = getActivity();
        if (activity == null) {
            return;
        }
        activity.runOnUiThread(() -> AppUpdateManagerFactory.create(activity)
                .getAppUpdateInfo()
                .addOnSuccessListener(activity, info -> {
                    if (info.updateAvailability() == UpdateAvailability.UPDATE_AVAILABLE) {
                        runOnRenderThread(() -> emitSignal("app_update_available"));
                    }
                }));
    }

    @UsedByGodot
    public void share_text(String text) {
        Activity activity = getActivity();
        if (activity == null) {
            return;
        }
        activity.runOnUiThread(() -> {
            Intent share = new Intent(Intent.ACTION_SEND);
            share.setType("text/plain");
            share.putExtra(Intent.EXTRA_TEXT, text);
            activity.startActivity(Intent.createChooser(share, "Share Daily Mind Exercise"));
        });
    }
}
