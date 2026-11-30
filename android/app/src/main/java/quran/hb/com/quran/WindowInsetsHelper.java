package quran.hb.com.quran;

import android.app.Activity;
import android.os.Build;
import android.view.View;
import android.view.Window;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import androidx.core.graphics.Insets;
import androidx.core.view.DisplayCutoutCompat;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;

public class WindowInsetsHelper {

    /**
     * Confines the activity strictly and precisely between the bottom edge of the
     * front camera punch-hole cutout at the top, and the native phone navigation bar
     * at the bottom. No extra margins or blank status bar borders are added, utilizing
     * 100% of the display between those two exact bounds.
     */
    public static void applySystemWindowInsets(final Activity activity) {
        if (activity == null) return;
        final Window window = activity.getWindow();
        if (window == null) return;

        // 1. Keep status bar hidden so no blank strip/battery/clock wastes space
        window.addFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN);
        window.clearFlags(WindowManager.LayoutParams.FLAG_FORCE_NOT_FULLSCREEN);

        // 2. Allow edge-to-edge drawing across cutout so we can measure and bound precisely
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                WindowManager.LayoutParams lp = window.getAttributes();
                lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
                window.setAttributes(lp);
            } catch (Exception ignored) {}
        }

        // 3. Keep status bar hidden, navigation bar visible
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            WindowInsetsController controller = window.getInsetsController();
            if (controller != null) {
                controller.hide(android.view.WindowInsets.Type.statusBars());
                controller.show(android.view.WindowInsets.Type.navigationBars());
            }
        } else {
            View decor = window.getDecorView();
            decor.setSystemUiVisibility(
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                | View.SYSTEM_UI_FLAG_FULLSCREEN
            );
        }

        // 4. Do not let system auto-inset decor view (we manage precise padding)
        WindowCompat.setDecorFitsSystemWindows(window, false);

        // 5. Inset content strictly between camera punch-hole bottom edge and navigation bar top edge
        final View content = window.getDecorView().findViewById(android.R.id.content);
        if (content != null) {
            ViewCompat.setOnApplyWindowInsetsListener(content, new androidx.core.view.OnApplyWindowInsetsListener() {
                @Override
                public WindowInsetsCompat onApplyWindowInsets(View v, WindowInsetsCompat insets) {
                    // Exact height of camera punch-hole cutout (0 if none)
                    int top = 0;
                    DisplayCutoutCompat cutout = insets.getDisplayCutout();
                    if (cutout != null) {
                        top = cutout.getSafeInsetTop();
                    }
                    if (top == 0) {
                        Insets cutoutInsets = insets.getInsets(WindowInsetsCompat.Type.displayCutout());
                        top = cutoutInsets.top;
                    }

                    // Exact height of native navigation bar
                    Insets navInsets = insets.getInsets(WindowInsetsCompat.Type.navigationBars());
                    int bottom = navInsets.bottom;

                    // Exact cutout insets for landscape
                    int left = (cutout != null) ? cutout.getSafeInsetLeft() : 0;
                    int right = (cutout != null) ? cutout.getSafeInsetRight() : 0;

                    // Pad exactly to bounds: top = camera hole bottom edge, bottom = native nav bar
                    v.setPadding(left, top, right, bottom);
                    return insets;
                }
            });
            ViewCompat.requestApplyInsets(content);
        }
    }
}
