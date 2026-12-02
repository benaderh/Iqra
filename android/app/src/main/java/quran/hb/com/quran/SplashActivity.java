package quran.hb.com.quran;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;

public class SplashActivity extends Activity {

    private static final int REQUEST_LEGACY_STORAGE = 1;
    private static final int REQUEST_MANAGE_STORAGE = 100;

    private boolean waitingForManageStorage = false;
    private boolean hasLaunched = false;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (!Environment.isExternalStorageManager()) {
                requestManageAllFilesPermission();
                return;
            }
        } else if (Build.VERSION.SDK_INT >= 23) {
            if (checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(new String[]{
                    android.Manifest.permission.WRITE_EXTERNAL_STORAGE,
                    android.Manifest.permission.READ_EXTERNAL_STORAGE
                }, REQUEST_LEGACY_STORAGE);
                return;
            }
        }

        launchMain();
    }

    private void requestManageAllFilesPermission() {
        waitingForManageStorage = true;
        try {
            Intent intent = new Intent(android.provider.Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION);
            intent.setData(android.net.Uri.parse("package:" + getPackageName()));
            startActivityForResult(intent, REQUEST_MANAGE_STORAGE);
        } catch (Exception e) {
            Intent intent = new Intent(android.provider.Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION);
            startActivityForResult(intent, REQUEST_MANAGE_STORAGE);
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (waitingForManageStorage && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (Environment.isExternalStorageManager()) {
                waitingForManageStorage = false;
                launchMain();
            }
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQUEST_MANAGE_STORAGE) {
            waitingForManageStorage = false;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && Environment.isExternalStorageManager()) {
                launchMain();
            } else {
                showStoragePermissionDialog();
            }
        }
    }

    private void showStoragePermissionDialog() {
        if (isFinishing()) return;
        new AlertDialog.Builder(this)
                .setTitle("صلاحية الوصول إلى الملفات")
                .setMessage("يرجى السماح بالوصول لإدارة جميع الملفات حتى يتمكن التطبيق من عرض صفحات المصحف.")
                .setCancelable(false)
                .setPositiveButton("السماح", new DialogInterface.OnClickListener() {
                    @Override
                    public void onClick(DialogInterface dialog, int which) {
                        requestManageAllFilesPermission();
                    }
                })
                .setNegativeButton("متابعة", new DialogInterface.OnClickListener() {
                    @Override
                    public void onClick(DialogInterface dialog, int which) {
                        launchMain();
                    }
                })
                .show();
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode == REQUEST_LEGACY_STORAGE) {
            // launch anyway, if denied it might crash but user can try again
            launchMain();
        }
    }

    private void launchMain() {
        if (hasLaunched || isFinishing()) return;
        hasLaunched = true;
        startActivity(new Intent(this, QMain.class));
        finish();
    }
}
