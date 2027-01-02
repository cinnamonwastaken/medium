/*
 * WineActivity class
 *
 * Copyright 2013-2017 Alexandre Julliard
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 *
 * This library is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public
 * License along with this library; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301, USA
 *
 * Changed for Medium (2026): starts from Medium's own folders, full screen, without copying files from the package.
 */

package org.winehq.wine;

import android.annotation.TargetApi;
import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.Rect;
import android.graphics.SurfaceTexture;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.preference.PreferenceManager;
import android.system.ErrnoException;
import android.util.Log;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.PointerIcon;
import android.view.Surface;
import android.view.TextureView;
import android.view.View;
import android.view.ViewGroup;
import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.CountDownLatch;

import static android.system.Os.setenv;
import static android.system.Os.getenv;

public class WineActivity extends androidx.activity.ComponentActivity implements app.medium.companion.GameHost
{
    private native void wine_init();
    public native void wine_desktop_changed( int width, int height );
    public native void wine_config_changed( int dpi );
    public native void wine_surface_changed( int hwnd, Surface surface, boolean opengl );
    public native boolean wine_motion_event( int hwnd, int action, int x, int y, int state, int vscroll );
    public native boolean wine_keyboard_event( int hwnd, int action, int keycode, int state );
    public native void wine_mouse_event( int flags, int x, int y, int wheel );

    private final String LOGTAG = "wine";

    private app.medium.companion.GameGlass glass;
    private Process process;
    private volatile boolean ending;
    /** When the game itself started; 0 before that: setting up Windows is no playing time. */
    private volatile long began;
    private float screenRate = 60;
    private boolean cursorShown = true;
    private long lastTurn;

    protected TopView top_view;
    protected WineWindow desktop_window;
    protected WineWindow message_window;
    private PointerIcon current_cursor;

    private static final Handler uiHandler = new Handler(Looper.getMainLooper());

    /** The program to start (a Windows path), its arguments, further variables as NAME=value. */
    public static final String EXTRA_PROGRAM = "program", EXTRA_ARGUMENTS = "arguments", EXTRA_ENVIRONMENT = "environment", EXTRA_DESKTOP = "desktop", EXTRA_LINES = "lines", EXTRA_NAME = "name", EXTRA_APP = "app", EXTRA_ID = "id";

    /** Windows' screen, in its own pixels; it is drawn larger or smaller to fill the phone. */
    private int desktopWidth, desktopHeight;
    private float desktopScale = 1;

    @Override
    public void onCreate(Bundle savedInstanceState)
    {
        super.onCreate( savedInstanceState );
        requestWindowFeature( android.view.Window.FEATURE_NO_TITLE );
        getWindow().addFlags( android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON );
        getWindow().getAttributes().layoutInDisplayCutoutMode = android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
        hideBars();
        // The fastest the screen can, 120 on most phones.
        android.view.Display.Mode best = getDisplay().getMode();
        for (android.view.Display.Mode m : getDisplay().getSupportedModes())
            if (m.getPhysicalWidth() == best.getPhysicalWidth() && m.getRefreshRate() > best.getRefreshRate()) best = m;
        screenRate = best.getRefreshRate();
        setRate( screenRate );
        setContentView( new View( this ));
        // Android brings the window of a game back after Medium was closed or updated, but the game is gone and so is its name.
        // Then only a fresh Play counts; without one the window goes away again.
        if (savedInstanceState == null && getIntent().hasExtra( EXTRA_PROGRAM )) begin();
        else getWindow().getDecorView().postDelayed( () -> { if (glass == null) finishAndRemoveTask(); }, 700 );
    }

    private void begin()
    {
        String program = getIntent().getStringExtra( EXTRA_PROGRAM ), name = getIntent().getStringExtra( EXTRA_NAME );
        int app = getIntent().getIntExtra( EXTRA_APP, 0 );
        glass = new app.medium.companion.GameGlass( this, name != null ? name : "Windows", app > 0 ? app : null,
                                                    Integer.toHexString( program == null ? 0 : program.toLowerCase( Locale.ROOT ).hashCode() ));
        new Thread( this::startWine ).start();
    }

    @Override
    protected void onNewIntent( android.content.Intent intent )
    {
        super.onNewIntent( intent );
        // Another game while this one still runs: Windows takes one at a time.
        String other = intent.getStringExtra( EXTRA_PROGRAM );
        if (glass == null) { if (other != null) { setIntent( intent ); begin(); } return; }
        if (other != null && !other.equalsIgnoreCase( getIntent().getStringExtra( EXTRA_PROGRAM ))) glass.first( intent.getStringExtra( EXTRA_NAME ));
    }

    private void setRate( float rate )
    {
        android.view.WindowManager.LayoutParams a = getWindow().getAttributes();
        a.preferredRefreshRate = rate;
        getWindow().setAttributes( a );
    }

    // What the touch controls need

    @Override public androidx.activity.ComponentActivity getActivity() { return this; }
    @Override public float scale() { return desktopScale; }
    @Override public kotlin.Pair<Float,Float> origin()
    {
        if (top_view == null) return new kotlin.Pair<>( 0f, 0f );
        return new kotlin.Pair<>( (top_view.getWidth() - desktopWidth * desktopScale) / 2, (top_view.getHeight() - desktopHeight * desktopScale) / 2 );
    }
    @Override public void mouse( int flags, int x, int y, int wheel )
    {
        if (desktop_window == null) return;
        if (flags == 1) lastTurn = System.nanoTime();
        wine_mouse_event( flags, x, y, wheel );
    }
    @Override public void key( int code, boolean down )
    {
        if (desktop_window != null) wine_keyboard_event( desktop_window.hwnd, down ? KeyEvent.ACTION_DOWN : KeyEvent.ACTION_UP, code, 0 );
    }
    /** The pointer is hidden, and the game has put it back since it was last moved. */
    @Override public boolean held()
    {
        long warp = frames == null ? 0 : frames.getLong( 16 );
        return !cursorShown && (warp != 0 && warp > lastTurn - 200000000L || frames != null && frames.getInt( 24 ) != 0);
    }
    private app.medium.companion.Pointer pointer = new app.medium.companion.Pointer( null, 0, 0 );
    @Override public app.medium.companion.Pointer pointer() { return pointer; }
    @Override public kotlin.Pair<Integer,Integer> screen() { return new kotlin.Pair<>( desktopWidth, desktopHeight ); }
    @Override public kotlin.Triple<Long,Integer,Integer> put() { return frames == null ? new kotlin.Triple<>( 0L, 0, 0 ) : new kotlin.Triple<>( frames.getLong( 16 ), frames.getInt( 28 ), frames.getInt( 32 ) ); }
    @Override public String program() { String p = getIntent().getStringExtra( EXTRA_PROGRAM ); return p == null ? "" : p; }
    @Override public void end()
    {
        if (ending) return;
        ending = true;
        String id = getIntent().getStringExtra( EXTRA_ID );
        long stoodStill = stood + (frozen ? System.currentTimeMillis() - frozenAt : 0);
        long minutes = began == 0 ? 0 : (System.currentTimeMillis() - began - stoodStill + 30000) / 60000;
        if (id != null && minutes > 0)
            try ( java.io.FileWriter w = new java.io.FileWriter( new File( getFilesDir(), "played" ), true )) { w.write( id + " " + minutes + "\n" ); }
            catch ( IOException e ) { Log.w( LOGTAG, "playing time not noted", e ); }
        // The card after a game: five minutes or more, and it did not end in a message about trouble.
        if (id != null && glass != null && glass.getTrouble() == null && began != 0 && System.currentTimeMillis() - began - stoodStill >= 300000)
            app.medium.companion.Recap.INSTANCE.note( this, id, String.valueOf( getIntent().getStringExtra( EXTRA_NAME )), getIntent().getIntExtra( EXTRA_APP, 0 ), (int) minutes );
        new Thread( () -> { stopWine(); runOnUiThread( () -> { finishAndRemoveTask(); app.medium.companion.Reports.INSTANCE.closes(); android.os.Process.killProcess( android.os.Process.myPid() ); } ); } ).start();
    }

    private void stopWine()
    {
        try
        {
            Map<String,String> env = environment( this );
            signal( android.system.OsConstants.SIGCONT );  // a frozen server does not answer
            ProcessBuilder stop = new ProcessBuilder( env.get( "WINESERVER" ), "-k" );
            stop.environment().putAll( env );
            stop.start().waitFor( 5, java.util.concurrent.TimeUnit.SECONDS );
        }
        catch ( Throwable e ) { Log.w( LOGTAG, "Windows was not stopped", e ); }
    }

    /** Every process of Windows, not this one. */
    private void signal( int what )
    {
        File[] all = new File( "/proc" ).listFiles();
        if (all == null) return;
        for (File f : all)
        {
            int pid;
            try { pid = Integer.parseInt( f.getName() ); } catch ( NumberFormatException e ) { continue; }
            if (pid == android.os.Process.myPid()) continue;
            try
            {
                String exe = android.system.Os.readlink( f + "/exe" );
                if (exe.endsWith( "/libwine.so" ) || exe.endsWith( "/libwineserver.so" )) android.system.Os.kill( pid, what );
            }
            catch ( android.system.ErrnoException e ) { /* another app's, or gone */ }
        }
    }

    /** Out of sight the game stands still, as with Pause on the computer: it neither goes on without its player nor empties the battery. */
    private boolean frozen;
    private volatile boolean playing, away;
    /** Since when, and how long before: that is not playing time. */
    private long frozenAt, stood;
    @Override
    protected void onStop()
    {
        super.onStop();
        away = true;
        freeze();
    }
    private void freeze()
    {
        if (away && playing && !ending && !frozen) { frozen = true; frozenAt = System.currentTimeMillis(); signal( android.system.OsConstants.SIGSTOP ); }
    }
    @Override
    protected void onStart()
    {
        super.onStart();
        away = false;
        if (frozen) { frozen = false; stood += System.currentTimeMillis() - frozenAt; signal( android.system.OsConstants.SIGCONT ); }
    }
    @Override
    protected void onDestroy()
    {
        super.onDestroy();
        app.medium.companion.Timing.INSTANCE.forget();
        if (!ending && glass != null) end();  // no window, no game; also while it was still being prepared
    }

    @Override
    protected void onPause()
    {
        super.onPause();
        if (glass != null) glass.getTouch().release();
    }

    @Override
    public boolean dispatchKeyEvent( KeyEvent event )
    {
        int code = event.getKeyCode();
        if (desktop_window != null && glass != null && !glass.getCovered() && glass.controller( event )) return true;
        if (code == KeyEvent.KEYCODE_BACK || event.isSystem() || desktop_window == null || glass == null || glass.getCovered()) return super.dispatchKeyEvent( event );
        if ((event.getFlags() & KeyEvent.FLAG_SOFT_KEYBOARD) == 0) glass.getTouch().stepAside();
        if (event.getAction() == KeyEvent.ACTION_MULTIPLE) return super.dispatchKeyEvent( event );
        return wine_keyboard_event( desktop_window.hwnd, event.getAction(), code, event.getMetaState() ) || super.dispatchKeyEvent( event );
    }

    @Override
    public boolean dispatchGenericMotionEvent( MotionEvent event )
    {
        return desktop_window != null && glass != null && !glass.getCovered() && glass.controller( event ) || super.dispatchGenericMotionEvent( event );
    }

    // The frames the games note down (struct frame_times in wineandroid.drv)

    private java.nio.MappedByteBuffer frames;

    private void openFrames( Map<String,String> env ) throws IOException
    {
        File f = new File( getCacheDir(), "frames" );
        try ( java.io.RandomAccessFile file = new java.io.RandomAccessFile( f, "rw" ))
        {
            file.setLength( 0 );
            file.setLength( 64 + 1024 * 16 );
            frames = file.getChannel().map( java.nio.channels.FileChannel.MapMode.READ_WRITE, 0, 64 + 1024 * 16 );
            frames.order( java.nio.ByteOrder.LITTLE_ENDIAN );
        }
        env.put( "WINEANDROIDFRAMES", f.toString() );
        env.put( "WINEANDROIDREFRESH", String.format( Locale.ROOT, "%.3f", screenRate ));
        uiHandler.post( this::watchFrames );
    }

    private long seen, seenAt, dialogAt;
    private volatile boolean shown;
    /** A question or a launcher draws no frames of its own; after a few seconds it is what there is to see. */
    private boolean dialog( long now )
    {
        boolean any = false;
        for (WineWindow w : win_map.values())
            if (w.visible && w.parent != null && w.parent == desktop_window && w.visible_rect.width() > 60 && w.visible_rect.height() > 40) any = true;
        if (!any) dialogAt = 0;
        else if (dialogAt == 0) dialogAt = now;
        return dialogAt != 0 && now - dialogAt > 6000000000L;
    }
    private void watchFrames()
    {
        long count = frames.getLong( 8 ), now = System.nanoTime();
        if (count > 3) app.medium.companion.Timing.INSTANCE.runs( true ); else if (dialog( now )) app.medium.companion.Timing.INSTANCE.forget();  // a question waits for the player
        if (count > 3 || dialog( now )) { shown = true; glass.setWaiting( null ); }
        if (seenAt != 0) glass.setFrames( Math.round( (count - seen) * 1e9 / (now - seenAt) ) + " fps" );
        seen = count; seenAt = now;
        // Some games write without end; only the last lines are ever read.
        File log = new File( getFilesDir(), "wine.log" );
        if (log.length() > 32 << 20) try { new java.io.FileOutputStream( log ).close(); } catch ( IOException e ) { /* next time */ }
        uiHandler.postDelayed( this::watchFrames, 1000 );
    }

    @Override
    public void onWindowFocusChanged( boolean focus )
    {
        super.onWindowFocusChanged( focus );
        if (focus) hideBars();
    }

    private void hideBars()
    {
        getWindow().setDecorFitsSystemWindows( false );
        android.view.WindowInsetsController bars = getWindow().getDecorView().getWindowInsetsController();
        if (bars == null) return;
        bars.setSystemBarsBehavior( android.view.WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE );
        bars.hide( android.view.WindowInsets.Type.systemBars() );
    }

    /** Where the engine lies (unpacked once) and where Windows lives. */
    public static File engine( Context c ) { return new File( c.getFilesDir(), "engine" ); }
    public static File windows( Context c ) { return new File( c.getFilesDir(), "windows" ); }

    /** Everything Wine needs to know. Its two programs come from the app's own package: Android starts none from the data folder. */
    public static Map<String,String> environment( Context c )
    {
        String own = c.getApplicationInfo().nativeLibraryDir;
        File lib = new File( engine( c ), "arm64-v8a/lib" );
        Map<String,String> env = new HashMap<>();
        env.put( "WINEPREFIX", windows( c ).toString() );
        env.put( "HOME", c.getFilesDir().toString() );
        env.put( "TMPDIR", c.getCacheDir().toString() );
        env.put( "WINEANDROIDNTDLL", new File( lib, "wine/aarch64-unix/ntdll.so" ).toString() );
        env.put( "WINEANDROIDLOADER", own + "/libwine.so" );
        env.put( "WINEANDROIDDATA", new File( engine( c ), "share/wine" ).toString() );
        env.put( "WINESERVER", own + "/libwineserver.so" );
        env.put( "LD_LIBRARY_PATH", lib + ":" + own );
        env.put( "WINEDEBUG", "-all,err+module" );  // names missing files; read when a game fails
        env.put( "WINEDLLOVERRIDES", "d3d8,d3d9,d3d10core,d3d11,d3d12,d3d12core,dxgi,opengl32,xinput1_1,xinput1_2,xinput1_3,xinput1_4,xinput9_1_0=n,b;winemenubuilder.exe=d" );  // DXVK, vkd3d-proton and Zink first
        env.put( "VKD3D_DEBUG", "err" );
        env.put( "VKD3D_LOG_FILE", app.medium.companion.Windows.LOG12 );  // read after a game that never showed a picture
        String locale = Locale.getDefault().getLanguage() + "_" + Locale.getDefault().getCountry() + ".UTF-8";
        env.put( "LC_ALL", locale );
        env.put( "LANG", locale );
        // Test copies only: one NAME=value per line changes what is logged.
        if (( c.getApplicationInfo().flags & android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE ) != 0)
            try { for (String l : java.nio.file.Files.readAllLines( new File( c.getFilesDir(), "env" ).toPath() )) { int i = l.indexOf( '=' ); if (i > 0) env.put( l.substring( 0, i ), l.substring( i + 1 )); } }
            catch (java.io.IOException e) { /* none */ }
        return env;
    }

    private void startWine()
    {
        try
        {
            app.medium.companion.Timing.INSTANCE.starts();
            stopWine();  // what a game window left behind that Android took away
            Map<String,String> env = environment( this );
            Rect screen = getWindowManager().getCurrentWindowMetrics().getBounds();
            int wide = Math.max( screen.width(), screen.height() ), high = Math.min( screen.width(), screen.height() );
            desktopHeight = Math.min( high, getIntent().getIntExtra( EXTRA_LINES, 720 ));
            desktopWidth = Math.round( (float)desktopHeight * wide / high / 8 ) * 8;
            String[] more = getIntent().getStringArrayExtra( EXTRA_ENVIRONMENT );
            if (more != null) for (String e : more) { int i = e.indexOf( '=' ); if (i > 0) env.put( e.substring( 0, i ), e.substring( i + 1 )); }
            // Set for this game: without DirectX 12 a game that also knows 11 takes that.
            if (env.remove( "MEDIUM_NO12" ) != null) env.put( "WINEDLLOVERRIDES", env.get( "WINEDLLOVERRIDES" ).replace( "d3d12,d3d12core,", "" ) + ";d3d12,d3d12core=d" );
            // The same start on the same driver already failed because the driver lacks something: say so at once, without starting and without another report.
            String known = app.medium.companion.Graphics.INSTANCE.known( this, start( env ));
            if (known != null)
            {
                app.medium.companion.Timing.INSTANCE.forget();
                glass.setInsist( () -> { app.medium.companion.Graphics.INSTANCE.forget( this, start( env )); new Thread( this::startWine ).start(); } );
                glass.setTrouble( known );
                return;
            }
            app.medium.companion.Here.INSTANCE.check( this, getIntent().getStringExtra( EXTRA_PROGRAM ));
            app.medium.companion.Step.Companion.note( app.medium.companion.Step.Prepares );
            app.medium.companion.Windows.INSTANCE.prepare( this, env, text -> { glass.setWaiting( text ); return kotlin.Unit.INSTANCE; } );
            // Two DXVK versions travel along; the driver decides which one this phone gets. MEDIUM_DXVK only exists in test copies (see environment).
            app.medium.companion.Windows.INSTANCE.direct3D( this, app.medium.companion.Graphics.INSTANCE.pick( env.get( "MEDIUM_DXVK" )));
            glass.setWaiting( app.medium.companion.ShelfKt.t( "Starting the game", "Das Spiel startet" ));
            openFrames( env );
            app.medium.companion.Windows.INSTANCE.forget12( this );
            for (Map.Entry<String,String> e : env.entrySet()) setenv( e.getKey(), e.getValue(), true );
            File libs = new File( engine( this ), "arm64-v8a/lib/wine/aarch64-unix" );
            for (String lib : new String[] { "ntdll.so", "win32u.so", "wineandroid.so" }) System.load( new File( libs, lib ).toString() );

            CountDownLatch latch = new CountDownLatch( 1 );
            runOnUiThread( () -> { try { wine_init(); } finally { latch.countDown(); } } );
            latch.await();

            ArrayList<String> cmd = new ArrayList<>();
            cmd.add( env.get( "WINEANDROIDLOADER" ));
            cmd.add( "c:\\windows\\system32\\explorer.exe" );
            String desktop = getIntent().getStringExtra( EXTRA_DESKTOP );
            cmd.add( "/desktop=" + (desktop != null ? desktop : "shell") + "," + desktopWidth + "x" + desktopHeight + ",android" );
            String program = getIntent().getStringExtra( EXTRA_PROGRAM );
            cmd.add( program != null ? program : "c:\\windows\\system32\\winecfg.exe" );
            String[] args = getIntent().getStringArrayExtra( EXTRA_ARGUMENTS );
            if (args != null) Collections.addAll( cmd, args );
            File log = new File( getFilesDir(), "wine.log" );
            new java.io.FileOutputStream( log ).close();  // empty; appending, so that it can be cut while the game runs
            ProcessBuilder wine = new ProcessBuilder( cmd ).redirectErrorStream( true ).redirectOutput( ProcessBuilder.Redirect.appendTo( log ));
            wine.directory( folder( program ));  // an app starts in "/", which it may not read
            wine.environment().putAll( env );  // Java hands on a copy made before setenv
            process = wine.start();
            app.medium.companion.Timing.INSTANCE.windowsIsUp();
            began = System.currentTimeMillis();
            app.medium.companion.Step.Companion.note( app.medium.companion.Step.Starts );
            playing = true;
            uiHandler.postDelayed( this::freeze, 1500 );  // the player left while it was being prepared
            int code = process.waitFor();
            playing = false;
            Log.i( LOGTAG, "Wine's first process ended with " + code );
            if (ending) return;
            long seconds = (System.currentTimeMillis() - began) / 1000;
            String missing = frames.getLong( 8 ) > 3 ? null : app.medium.companion.Windows.INSTANCE.missing( this );
            if (missing != null) { app.medium.companion.Graphics.INSTANCE.remember( this, start( env ), missing ); glass.setTrouble( app.medium.companion.Graphics.INSTANCE.told( missing )); glass.failed( "The graphics driver lacks something a game needs", code, null, missing, seconds, true ); }
            // A crash, early or late: the player is told, and can send a report. (The window of Wine's debugger counts as shown.)
            else if (glass.crashed())
            {
                boolean early = seconds < 30;
                glass.failed( early ? "A Windows game crashed while it was starting" : "A Windows game crashed", code, null, null, seconds, true );
                glass.setTrouble( early ? app.medium.companion.ShelfKt.t( "The game crashed while it was starting.", "Das Spiel ist beim Starten abgestürzt." )
                    : app.medium.companion.ShelfKt.t( "The game crashed.", "Das Spiel ist abgestürzt." ));
            }
            // Its own window, but never a picture: a game that shows an error message of its own ends like this. A plain Windows program may too, so it is a question.
            else if (shown && frames.getLong( 8 ) <= 3 && seconds < 90)
            {
                glass.failed( "A Windows game ended without drawing anything", code, null, null, seconds, true );
                glass.setTrouble( app.medium.companion.ShelfKt.t( "The game has ended. If it showed an error, a report helps.", "Das Spiel ist zu Ende. Falls es einen Fehler gezeigt hat, hilft ein Bericht." ));
            }
            else if (shown)
            {
                // It drew, but not for long: nobody is asked, the window just closes. The report goes only if the player allowed reports.
                if (seconds < 30) { glass.failed( "A Windows game ended soon after it started", code, null, null, seconds, false ); app.medium.companion.Reports.INSTANCE.settle(); }
                runOnUiThread( this::end );
            }
            else { glass.failed( "A Windows game ended right after it started", code, null, null, seconds, true ); glass.setTrouble( app.medium.companion.ShelfKt.t( "The game ended right after it started.", "Das Spiel ist gleich nach dem Start wieder ausgegangen." )); }
        }
        catch ( Throwable e )
        {
            Log.e( LOGTAG, "Wine did not start", e );
            if (ending) return;
            if (!( e instanceof app.medium.companion.Here.Trouble )) glass.failed( "Windows did not start on the phone", 0, e, null, 0, true );
            glass.setTrouble( e instanceof app.medium.companion.Here.Trouble ? e.getMessage()
                : app.medium.companion.ShelfKt.t( "Windows did not start. Try it once more.", "Windows ist nicht gestartet. Versuch es noch einmal." ));
        }
    }

    /** What was started and how. Other arguments (-dx11 for example), an update of the game or the other DXVK make it a new start, worth trying. */
    private String start( Map<String,String> env )
    {
        String[] args = getIntent().getStringArrayExtra( EXTRA_ARGUMENTS ), more = getIntent().getStringArrayExtra( EXTRA_ENVIRONMENT );
        String program = getIntent().getStringExtra( EXTRA_PROGRAM );
        File file = program == null ? null : new File( folder( program ), program.substring( program.lastIndexOf( '\\' ) + 1 ));
        return program + "\n" + (file == null ? 0 : file.lastModified()) + "\n" + app.medium.companion.Graphics.INSTANCE.pick( env.get( "MEDIUM_DXVK" )).getVersion() + "\n" + java.util.Arrays.toString( args ) + "\n" + java.util.Arrays.toString( more );
    }

    /** The folder a program lies in; games look for their files where they are started. */
    private File folder( String program )
    {
        if (program == null || !program.startsWith( "g:\\" )) return windows( this );
        File f = new File( app.medium.companion.Windows.INSTANCE.games( this ), program.substring( 3 ).replace( '\\', '/' )).getParentFile();
        return f != null && f.isDirectory() ? f : windows( this );
    }

    //
    // Generic Wine window class
    //

    private HashMap<Integer,WineWindow> win_map = new HashMap<Integer,WineWindow>();

    protected class WineWindow
    {
        static protected final int HWND_MESSAGE = 0xfffffffd;
        static protected final int SWP_NOZORDER = 0x04;
        static protected final int WS_VISIBLE = 0x10000000;

        protected int hwnd;
        protected int owner;
        protected int style;
        protected boolean visible;
        protected Rect visible_rect;
        protected Rect client_rect;
        protected WineWindow parent;
        protected ArrayList<WineWindow> children;
        protected Surface window_surface;
        protected Surface client_surface;
        protected SurfaceTexture window_surftex;
        protected SurfaceTexture client_surftex;
        protected WineWindowGroup window_group;
        protected WineWindowGroup client_group;

        public WineWindow( int w, WineWindow parent )
        {
            Log.i( LOGTAG, String.format( "create hwnd %08x", w ));
            hwnd = w;
            owner = 0;
            style = 0;
            visible = false;
            visible_rect = client_rect = new Rect( 0, 0, 0, 0 );
            this.parent = parent;
            children = new ArrayList<WineWindow>();
            win_map.put( w, this );
            if (parent != null) parent.children.add( this );
        }

        public void destroy()
        {
            Log.i( LOGTAG, String.format( "destroy hwnd %08x", hwnd ));
            visible = false;
            win_map.remove( hwnd );
            if (parent != null) parent.children.remove( this );
            destroy_window_groups();
        }

        public WineWindowGroup create_window_groups()
        {
            if (client_group != null) return client_group;
            window_group = new WineWindowGroup( this );
            client_group = new WineWindowGroup( this );
            window_group.addView( client_group );
            client_group.set_layout( client_rect.left - visible_rect.left,
                                     client_rect.top - visible_rect.top,
                                     client_rect.right - visible_rect.left,
                                     client_rect.bottom - visible_rect.top );
            if (parent != null)
            {
                parent.create_window_groups();
                if (visible) add_view_to_parent();
                window_group.set_layout( visible_rect.left, visible_rect.top,
                                         visible_rect.right, visible_rect.bottom );
            }
            return client_group;
        }

        public void destroy_window_groups()
        {
            if (window_group != null)
            {
                if (parent != null && parent.client_group != null) remove_view_from_parent();
                window_group.destroy_view();
            }
            if (client_group != null) client_group.destroy_view();
            window_group = null;
            client_group = null;
        }

        public View create_whole_view()
        {
            if (window_group == null) create_window_groups();
            window_group.create_view( false ).layout( 0, 0, visible_rect.right - visible_rect.left, visible_rect.bottom - visible_rect.top );
            return window_group;
        }

        public void create_client_view()
        {
            if (client_group == null) create_window_groups();
            Log.i( LOGTAG, String.format( "creating client view %08x %s", hwnd, client_rect ));
            client_group.create_view( true ).layout( 0, 0, client_rect.right - client_rect.left,
                                                     client_rect.bottom - client_rect.top );
        }

        protected void add_view_to_parent()
        {
            int pos = parent.client_group.getChildCount() - 1;

            // the content view is always last
            if (pos >= 0 && parent.client_group.getChildAt( pos ) == parent.client_group.get_content_view()) pos--;

            for (int i = 0; i < parent.children.size() && pos >= 0; i++)
            {
                WineWindow child = parent.children.get( i );
                if (child == this) break;
                if (!child.visible) continue;
                if (child == ((WineWindowGroup)parent.client_group.getChildAt( pos )).get_window()) pos--;
            }
            parent.client_group.addView( window_group, pos + 1 );
        }

        protected void remove_view_from_parent()
        {
            parent.client_group.removeView( window_group );
        }

        protected void set_zorder( WineWindow prev )
        {
            int pos = -1;

            parent.children.remove( this );
            if (prev != null) pos = parent.children.indexOf( prev );
            parent.children.add( pos + 1, this );
        }

        protected void sync_views_zorder()
        {
            int i, j;

            for (i = parent.children.size() - 1, j = 0; i >= 0; i--)
            {
                WineWindow child = parent.children.get( i );
                if (!child.visible) continue;
                View child_view = parent.client_group.getChildAt( j );
                if (child_view == parent.client_group.get_content_view()) continue;
                if (child != ((WineWindowGroup)child_view).get_window()) break;
                j++;
            }
            while (i >= 0)
            {
                WineWindow child = parent.children.get( i-- );
                if (child.visible) child.window_group.bringToFront();
            }
        }

        public void pos_changed( int flags, int insert_after, int owner, int style,
                                 Rect window_rect, Rect client_rect, Rect visible_rect )
        {
            boolean was_visible = visible;
            this.visible_rect = visible_rect;
            this.client_rect = client_rect;
            this.style = style;
            this.owner = owner;
            visible = (style & WS_VISIBLE) != 0;

            Log.i( LOGTAG, String.format( "pos changed hwnd %08x after %08x owner %08x style %08x win %s client %s visible %s flags %08x",
                                          hwnd, insert_after, owner, style, window_rect, client_rect, visible_rect, flags ));

            if ((flags & SWP_NOZORDER) == 0 && parent != null) set_zorder( get_window( insert_after ));

            if (window_group != null)
            {
                window_group.set_layout( visible_rect.left, visible_rect.top,
                                         visible_rect.right, visible_rect.bottom );
                if (parent != null)
                {
                    if (!was_visible && (style & WS_VISIBLE) != 0) add_view_to_parent();
                    else if (was_visible && (style & WS_VISIBLE) == 0) remove_view_from_parent();
                    else if (visible && (flags & SWP_NOZORDER) == 0) sync_views_zorder();
                }
            }

            if (client_group != null)
                client_group.set_layout( client_rect.left - visible_rect.left,
                                         client_rect.top - visible_rect.top,
                                         client_rect.right - visible_rect.left,
                                         client_rect.bottom  - visible_rect.top );
        }

        public void set_parent( WineWindow new_parent )
        {
            Log.i( LOGTAG, String.format( "set parent hwnd %08x parent %08x -> %08x",
                                          hwnd, parent.hwnd, new_parent.hwnd ));
            if (window_group != null)
            {
                if (visible) remove_view_from_parent();
                new_parent.create_window_groups();
                window_group.set_layout( visible_rect.left, visible_rect.top,
                                         visible_rect.right, visible_rect.bottom );
            }
            parent.children.remove( this );
            parent = new_parent;
            parent.children.add( this );
            if (visible && window_group != null) add_view_to_parent();
        }

        public int get_hwnd()
        {
            return hwnd;
        }

        private void update_surface( boolean is_client )
        {
            if (is_client)
            {
                Log.i( LOGTAG, String.format( "set client surface hwnd %08x %s", hwnd, client_surface ));
                if (client_surface != null) wine_surface_changed( hwnd, client_surface, true );
            }
            else
            {
                Log.i( LOGTAG, String.format( "set window surface hwnd %08x %s", hwnd, window_surface ));
                if (window_surface != null) wine_surface_changed( hwnd, window_surface, false );
            }
        }

        public void set_surface( SurfaceTexture surftex, boolean is_client )
        {
            if (is_client)
            {
                if (surftex == null) client_surface = null;
                else if (surftex != client_surftex)
                {
                    client_surftex = surftex;
                    client_surface = new Surface( surftex );
                }
            }
            else
            {
                if (surftex == null) window_surface = null;
                else if (surftex != window_surftex)
                {
                    window_surftex = surftex;
                    window_surface = new Surface( surftex );
                }
            }
            update_surface( is_client );
        }

        public void get_event_pos( MotionEvent event, int[] pos )
        {
            pos[0] = Math.round( event.getX() + window_group.getLeft() );
            pos[1] = Math.round( event.getY() + window_group.getTop() );
        }
    }

    //
    // Window group for a Wine window, optionally containing a content view
    //

    protected class WineWindowGroup extends ViewGroup
    {
        private WineView content_view;
        private WineWindow win;

        WineWindowGroup( WineWindow win )
        {
            super( WineActivity.this );
            this.win = win;
            setVisibility( View.VISIBLE );
        }

        /* wrapper for layout() making sure that the view is not empty */
        public void set_layout( int left, int top, int right, int bottom )
        {
            if (right <= left + 1) right = left + 2;
            if (bottom <= top + 1) bottom = top + 2;
            layout( left, top, right, bottom );
        }

        @Override
        protected void onLayout( boolean changed, int left, int top, int right, int bottom )
        {
            if (content_view != null) content_view.layout( 0, 0, right - left, bottom - top );
        }

        public WineView create_view( boolean is_client )
        {
            if (content_view != null) return content_view;
            content_view = new WineView( WineActivity.this, win, is_client );
            addView( content_view );
            return content_view;
        }

        public void destroy_view()
        {
            if (content_view == null) return;
            removeView( content_view );
            content_view = null;
        }

        public WineView get_content_view()
        {
            return content_view;
        }

        public WineWindow get_window()
        {
            return win;
        }
    }

    // View used for all Wine windows, backed by a TextureView

    protected class WineView extends TextureView implements TextureView.SurfaceTextureListener
    {
        private WineWindow window;
        private boolean is_client;

        public WineView( Context c, WineWindow win, boolean client )
        {
            super( c );
            window = win;
            is_client = client;
            setSurfaceTextureListener( this );
            setVisibility( VISIBLE );
            setOpaque( false );
            setFocusable( !client );
            setFocusableInTouchMode( !client );
        }

        public WineWindow get_window()
        {
            return window;
        }

        @Override
        public void onSurfaceTextureAvailable( SurfaceTexture surftex, int width, int height )
        {
            Log.i( LOGTAG, String.format( "onSurfaceTextureAvailable win %08x %dx%d %s",
                                          window.hwnd, width, height, is_client ? "client" : "whole" ));
            window.set_surface( surftex, is_client );
        }

        @Override
        public void onSurfaceTextureSizeChanged( SurfaceTexture surftex, int width, int height )
        {
            Log.i( LOGTAG, String.format( "onSurfaceTextureSizeChanged win %08x %dx%d %s",
                                          window.hwnd, width, height, is_client ? "client" : "whole" ));
            window.set_surface( surftex, is_client);
        }

        @Override
        public boolean onSurfaceTextureDestroyed( SurfaceTexture surftex )
        {
            Log.i( LOGTAG, String.format( "onSurfaceTextureDestroyed win %08x %s",
                                          window.hwnd, is_client ? "client" : "whole" ));
            window.set_surface( null, is_client );
            return false;  // hold on to the texture since the app may still be using it
        }

        @Override
        public void onSurfaceTextureUpdated(SurfaceTexture surftex)
        {
        }

        @TargetApi(24)
        public PointerIcon onResolvePointerIcon( MotionEvent event, int index )
        {
            return current_cursor;
        }

        @Override
        public boolean onGenericMotionEvent( MotionEvent event )
        {
            if (is_client) return false;  // let the whole window handle it
            if (window.parent != null && window.parent != desktop_window) return false;  // let the parent handle it

            if ((event.getSource() & InputDevice.SOURCE_CLASS_POINTER) != 0)
            {
                /* Primary button press/release is also reported through touch down/up
                 * on some Android devices. Sending both paths to Wine leaves it with
                 * duplicate mouse button events, which can desynchronize button state
                 * and break capture/activation after window moves.
                 */
                if ((event.getActionMasked() == MotionEvent.ACTION_BUTTON_PRESS ||
                     event.getActionMasked() == MotionEvent.ACTION_BUTTON_RELEASE) &&
                    event.getActionButton() == MotionEvent.BUTTON_PRIMARY)
                    return true;

                int[] pos = new int[2];
                window.get_event_pos( event, pos );
                return wine_motion_event( window.hwnd, event.getAction(), pos[0], pos[1],
                                          event.getButtonState(), (int)event.getAxisValue(MotionEvent.AXIS_VSCROLL)  );
            }
            return super.onGenericMotionEvent(event);
        }

        @Override
        public boolean onTouchEvent( MotionEvent event )
        {
            if (is_client) return false;  // let the whole window handle it
            if (window.parent != null && window.parent != desktop_window) return false;  // let the parent handle it

            int[] pos = new int[2];
            window.get_event_pos( event, pos );
            return wine_motion_event( window.hwnd, event.getAction(), pos[0], pos[1],
                                      event.getButtonState(), 0 );
        }

        @Override
        public boolean dispatchKeyEvent( KeyEvent event )
        {
            Log.i( LOGTAG, String.format( "view key event win %08x action %d keycode %d (%s)",
                                          window.hwnd, event.getAction(), event.getKeyCode(),
                                          KeyEvent.keyCodeToString( event.getKeyCode() )));;
            boolean ret = wine_keyboard_event( window.hwnd, event.getAction(), event.getKeyCode(),
                                               event.getMetaState() );
            if (!ret) ret = super.dispatchKeyEvent(event);
            return ret;
        }
    }

    // The top-level desktop view group

    protected class TopView extends ViewGroup
    {
        public TopView( Context context )
        {
            super( context );
            message_window = new WineWindow( WineWindow.HWND_MESSAGE, null );
            message_window.create_window_groups();
        }

        @Override
        protected void onSizeChanged( int width, int height, int old_width, int old_height )
        {
            Log.i( LOGTAG, String.format( "desktop size %dx%d", width, height ));
            desktopScale = Math.min( (float)width / desktopWidth, (float)height / desktopHeight );
            place_desktop();
            wine_desktop_changed( desktopWidth, desktopHeight );
        }

        @Override
        protected void onLayout( boolean changed, int left, int top, int right, int bottom )
        {
            // nothing to do
        }
    }

    private void place_desktop()
    {
        if (desktop_window == null || desktop_window.window_group == null) return;
        View v = desktop_window.window_group;
        v.setPivotX( 0 );
        v.setPivotY( 0 );
        v.setScaleX( desktopScale );
        v.setScaleY( desktopScale );
        v.setTranslationX( (top_view.getWidth() - desktopWidth * desktopScale) / 2 );
        v.setTranslationY( (top_view.getHeight() - desktopHeight * desktopScale) / 2 );
    }

    protected WineWindow get_window( int hwnd )
    {
        return win_map.get( hwnd );
    }

    // Entry points for the device driver

    public void create_desktop_view()
    {
        Log.i( LOGTAG, "create desktop view ");
        ViewGroup content = findViewById( android.R.id.content );
        content.addView( top_view = new TopView( this ), 0, new ViewGroup.LayoutParams( -1, -1 ));
        wine_config_changed( 96 );
    }

    public void create_window( int hwnd, boolean is_desktop, boolean opengl, int parent )
    {
        WineWindow win = get_window( hwnd );
        if (win == null)
        {
            win = new WineWindow( hwnd, is_desktop ? null : get_window( parent ) );
            win.create_window_groups();
            if (win.parent == desktop_window) win.create_whole_view();
            if (is_desktop)
            {
                desktop_window = win;
                top_view.addView( desktop_window.create_whole_view() );
                place_desktop();
                desktop_window.client_group.bringToFront();
                desktop_window.window_group.get_content_view().requestFocus();
            }
        }
        if (opengl) win.create_client_view();
    }

    public void destroy_window( int hwnd )
    {
        WineWindow win = get_window( hwnd );
        if (win != null) win.destroy();
    }

    public void set_window_parent( int hwnd, int parent )
    {
        WineWindow win = get_window( hwnd );
        if (win == null) return;
        win.set_parent( get_window( parent ) );
        if (win.parent == desktop_window) win.create_whole_view();
    }

    @TargetApi(24)
    public void set_cursor( int id, int width, int height, int hotspotx, int hotspoty, int bits[] )
    {
        cursorShown = id != 0 || bits != null;
        pointer = cursorShown ? new app.medium.companion.Pointer( bits == null ? null : Bitmap.createBitmap( bits, width, height, Bitmap.Config.ARGB_8888 ), hotspotx, hotspoty ) : null;
        if (glass != null) glass.getTouch().invalidate();
        if (bits != null)
        {
            Bitmap bitmap = Bitmap.createBitmap( bits, width, height, Bitmap.Config.ARGB_8888 );
            current_cursor = PointerIcon.create( bitmap, hotspotx, hotspoty );
        }
        else current_cursor = PointerIcon.getSystemIcon( this, id );
    }

    public void window_pos_changed( int hwnd, int flags, int insert_after, int owner, int style,
                                    Rect window_rect, Rect client_rect, Rect visible_rect )
    {
        WineWindow win = get_window( hwnd );
        if (win != null)
            win.pos_changed( flags, insert_after, owner, style, window_rect, client_rect, visible_rect );
    }

    /* Always post to the UI thread handler instead of using runOnUiThread().
     * runOnUiThread() may execute the runnable immediately if already on the
     * UI thread, which can break assumptions about ordering and lead to crashes.
     * We need deferred execution to preserve the original asynchronous behavior.
     */
    private void postToUiThread(Runnable r) {
        uiHandler.post(r);
    }

    public void createDesktopView()
    {
        postToUiThread( new Runnable() { public void run() { create_desktop_view(); }} );
    }

    public void createWindow( final int hwnd, final boolean is_desktop, final boolean opengl, final int parent )
    {
        postToUiThread( new Runnable() { public void run() { create_window( hwnd, is_desktop, opengl, parent ); }} );
    }

    public void destroyWindow( final int hwnd )
    {
        postToUiThread( new Runnable() { public void run() { destroy_window( hwnd ); }} );
    }

    public void setParent( final int hwnd, final int parent )
    {
        postToUiThread( new Runnable() { public void run() { set_window_parent( hwnd, parent ); }} );
    }

    public void setCursor( final int id, final int width, final int height,
                           final int hotspotx, final int hotspoty, final int bits[] )
    {
        if (Build.VERSION.SDK_INT < 24) return;
        postToUiThread( new Runnable() { public void run() { set_cursor( id, width, height, hotspotx, hotspoty, bits ); }} );
    }

    public void windowPosChanged( final int hwnd, final int flags, final int insert_after,
                                  final int owner, final int style,
                                  final int window_left, final int window_top,
                                  final int window_right, final int window_bottom,
                                  final int client_left, final int client_top,
                                  final int client_right, final int client_bottom,
                                  final int visible_left, final int visible_top,
                                  final int visible_right, final int visible_bottom )
    {
        final Rect window_rect = new Rect( window_left, window_top, window_right, window_bottom );
        final Rect client_rect = new Rect( client_left, client_top, client_right, client_bottom );
        final Rect visible_rect = new Rect( visible_left, visible_top, visible_right, visible_bottom );
        postToUiThread( new Runnable() {
            public void run() { window_pos_changed( hwnd, flags, insert_after, owner, style,
                                                    window_rect, client_rect, visible_rect ); }} );
    }
}
