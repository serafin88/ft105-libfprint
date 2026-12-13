using System.IO.Pipes; using System; using System.IO; using System.Reflection; using System.Diagnostics; using System.Collections.Generic; using System.Security.Cryptography; class FT105Launcher { static string Hash(Stream s){using(var h=SHA256.Create())return BitConverter.ToString(h.ComputeHash(s)).Replace("-","").ToLowerInvariant();} static void Check(string d){if((File.GetAttributes(d)&FileAttributes.ReparsePoint)!=0)throw new IOException("Unexpected link");} static string Quote(string s){string q=((char)39).ToString();return q+s.Replace(q,q+q)+q;} 
static int Report(int code, string stage, List<string> trace) {
    finished=true;
    string detail = "No diagnostic log could be saved.";
    try {
        string log = Path.Combine(Path.GetTempPath(), "FT105-Launcher-" + Guid.NewGuid().ToString("N") + ".log");
        using (var stream = new FileStream(log, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        using (var writer = new StreamWriter(stream)) {
            writer.WriteLine(DateTime.UtcNow.ToString("o"));
            writer.WriteLine("Stage: " + stage);
            foreach (string entry in trace) writer.WriteLine(entry);
            writer.WriteLine("Exit: " + code);
        }
        detail = "Diagnostic log:\r\n" + log;
    } catch (Exception) {}
    string message = "FT105 encountered an error during " + stage + ".\r\nExit code: " + code + "\r\n\r\n" + detail;
    try {
        System.Windows.Forms.MessageBox.Show(message, "FT105 Fingerprint Driver Manager",
            System.Windows.Forms.MessageBoxButtons.OK, System.Windows.Forms.MessageBoxIcon.Error);
    } catch (Exception) { try { Console.Error.WriteLine(message); } catch (Exception) {} }
    return code;
}

sealed class StartupWindow : System.Windows.Forms.Form {
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override System.Windows.Forms.CreateParams CreateParams {
        get { var p=base.CreateParams; p.ExStyle |= 0x08000000; return p; }
    }
    public StartupWindow() {
        Text="FT105 Fingerprint Driver Manager";
        StartPosition=System.Windows.Forms.FormStartPosition.CenterScreen;
        FormBorderStyle=System.Windows.Forms.FormBorderStyle.FixedDialog;
        ControlBox=false; ShowInTaskbar=false; TopMost=true;
        ClientSize=new System.Drawing.Size(368,92);
        BackColor=System.Drawing.Color.FromArgb(21,27,34);
        var heading=new System.Windows.Forms.Label();
        heading.AutoSize=true; heading.Left=18; heading.Top=16;
        heading.Text="FT105 Fingerprint Driver Manager";
        heading.ForeColor=System.Drawing.Color.Turquoise;
        var line=new System.Windows.Forms.Label();
        line.Left=18; line.Top=43; line.Width=335; line.Height=24;
        line.ForeColor=System.Drawing.Color.White; line.Text=phase;
        var bar=new System.Windows.Forms.ProgressBar();
        bar.Dock=System.Windows.Forms.DockStyle.Bottom; bar.Height=6;
        bar.Style=System.Windows.Forms.ProgressBarStyle.Marquee;
        Controls.Add(heading); Controls.Add(line); Controls.Add(bar);
        var timer=new System.Windows.Forms.Timer();
        timer.Interval=60;
        timer.Tick+=delegate {
            if(finished){timer.Stop(); Close(); return;}
            if(line.Text!=phase)line.Text=phase;
        };
        Disposed+=delegate {timer.Dispose();};
        timer.Start();
    }
}
static volatile bool finished;
static volatile string phase="Starting application...";
static void ShowStartup(){
    try {
        System.Windows.Forms.Application.EnableVisualStyles();
        if(finished)return;
        using(var form=new StartupWindow()){
            if(!finished)System.Windows.Forms.Application.Run(form);
        }
    } catch(Exception) { /* Optional display only. */ }
}
static void StartIndicator(){
    try {
        var thread=new System.Threading.Thread(ShowStartup);
        thread.IsBackground=true;
        thread.SetApartmentState(System.Threading.ApartmentState.STA);
        thread.Start();
    } catch(Exception) { /* Continue with console status. */ }
}
static int Main(string[] options) {
    if(options.Length>1 || (options.Length==1 && options[0]!="--conhost")) return Report(2,"argument validation",new List<string>{"Only --conhost is supported."});
    StartIndicator();
    try { return Run(options.Length==1); }
    catch (Exception ex) { return Report(1, "initialization", new List<string> { ex.ToString() }); }
}
[System.Runtime.InteropServices.DllImport("kernel32.dll", SetLastError=true)]
static extern bool GetNamedPipeClientProcessId(Microsoft.Win32.SafeHandles.SafePipeHandle pipe, out uint pid);

static PipeSecurity LocalUserOnly() {
    var acl = new PipeSecurity();
    acl.SetAccessRuleProtection(true, false);
    using (var user = System.Security.Principal.WindowsIdentity.GetCurrent()) {
        acl.AddAccessRule(new PipeAccessRule(user.User, PipeAccessRights.FullControl,
            System.Security.AccessControl.AccessControlType.Allow));
    }
    return acl;
}

static int Run(bool forceConhost){
var a=Assembly.GetExecutingAssembly(); string[] files={__FT105_FILES__}; string data=Path.GetDirectoryName(a.Location),root=Path.Combine(Path.GetTempPath(),"FT105-"+Guid.NewGuid().ToString("N")),dir=Path.Combine(root,"source"); var owned=new List<string>(); var locks=new List<FileStream>(); var trace=new List<string>(); trace.Add(root);int rc=0; string stage="startup checks";  if(Directory.Exists(root)||File.Exists(root)||a.GetManifestResourceNames().Length!=6)return Report(10,stage,trace); try{
 stage="temporary folder creation"; Directory.CreateDirectory(root); Check(root); Directory.CreateDirectory(dir); Check(dir); 
 stage="resource verification"; phase="Verifying application files..."; for(int i=0;i<files.Length;i+=2){string name=files[i],path=Path.Combine(dir,name); using(var s=a.GetManifestResourceStream(name)){if(s==null||Hash(s)!=files[i+1])throw new InvalidDataException(name); s.Position=0; using(var f=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None)){owned.Add(path);s.CopyTo(f);}} var read=File.OpenRead(path); locks.Add(read); if(Hash(read)!=files[i+1])throw new InvalidDataException(name);} if(Directory.GetFileSystemEntries(dir).Length!=6)throw new IOException("Inventory mismatch"); 
 stage="terminal startup"; phase="Starting Windows PowerShell..."; string ps=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe"); string wt=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),@"Microsoft\WindowsApps\wt.exe"); bool useWt=!forceConhost && File.Exists(wt); string token=Path.GetFileName(root); string cmd="$ErrorActionPreference=\"Stop\"; $c=[IO.Pipes.NamedPipeClientStream]::new(\".\",\""+token+"\",[IO.Pipes.PipeDirection]::In,[IO.Pipes.PipeOptions]::Asynchronous); try { $c.Connect(10000); $buf=[byte[]]::new(1); $ar=$c.BeginRead($buf,0,1,$null,$null); if(!$ar.AsyncWaitHandle.WaitOne(10000) -or $c.EndRead($ar) -ne 1 -or $buf[0] -ne 1){exit 1} } finally { $c.Dispose() }; Write-Host 'FT105 Fingerprint Driver Manager' -ForegroundColor Cyan; Write-Host 'Loading driver manager...'; & "+Quote(Path.Combine(dir,"fingerprint-driver-manager.ps1"))+" -Portable -DataRoot "+Quote(data)+"; exit $LASTEXITCODE"; if(!useWt)cmd="try { [Console]::Title=\"FT105 Fingerprint Driver Manager\" } catch {}; try { $w=[Math]::Min(52,[Console]::LargestWindowWidth); $h=[Math]::Min(38,[Console]::LargestWindowHeight); [Console]::SetBufferSize([Math]::Max($w,[Console]::BufferWidth),[Math]::Max(300,[Console]::BufferHeight)); [Console]::SetWindowPosition(0,0); [Console]::SetWindowSize($w,$h) } catch {}; try { [Console]::SetBufferSize([Console]::WindowWidth,[Console]::BufferHeight) } catch {}; "+cmd; string args="-NoLogo -NoProfile -ExecutionPolicy RemoteSigned -EncodedCommand "+Convert.ToBase64String(System.Text.Encoding.Unicode.GetBytes(cmd)); using(var pipe=new NamedPipeServerStream(token,PipeDirection.Out,1,PipeTransmissionMode.Byte,PipeOptions.Asynchronous,4096,4096,LocalUserOnly())){var wait=pipe.BeginWaitForConnection(null,null);  var si=useWt?new ProcessStartInfo(wt,"-w new --size 52,38 new-tab --title \"FT105 Fingerprint Driver Manager\" \""+ps+"\" "+args):new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"conhost.exe"),"\""+ps+"\" "+args); si.UseShellExecute=false; si.WorkingDirectory=Environment.SystemDirectory; using(var launcher=Process.Start(si)){if(!wait.AsyncWaitHandle.WaitOne(20000))throw new TimeoutException("Terminal timeout"); 
 stage="process verification"; phase="Verifying PowerShell process..."; pipe.EndWaitForConnection(wait); 
 uint client;
 if(!GetNamedPipeClientProcessId(pipe.SafePipeHandle,out client) || client==0 || client>int.MaxValue)
     throw new IOException("Cannot identify pipe client");
 using(var child=Process.GetProcessById((int)client)){
     var handle=child.Handle;
     using(var self=Process.GetCurrentProcess()){
         if(child.SessionId!=self.SessionId || child.HasExited ||
            !String.Equals(child.MainModule.FileName,ps,StringComparison.OrdinalIgnoreCase))
             throw new IOException("Unexpected process");
     }
     pipe.WriteByte(1); finished=true;
     trace.Add("MENU: "+client);
 stage="manager execution"; child.WaitForExit();rc=child.ExitCode;}}}}catch(Exception e){trace.Add("FAILED: "+e.ToString());rc=1;}finally{finished=true;foreach(var f in locks)f.Dispose();try{Check(root);Check(dir);foreach(string p in owned)File.Delete(p);Directory.Delete(dir,false);Directory.Delete(root,false);}catch(Exception e){trace.Add("CLEANUP FAILED: "+e.ToString());if(rc==0){rc=8;stage="temporary file cleanup";}else stage+=" and cleanup";}} return rc==0 ? 0 : Report(rc,stage,trace);} }