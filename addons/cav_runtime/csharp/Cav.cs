// CavRuntime and CavTask for C#: the same objects GDScript sees, with types, and calls that can be
// awaited. Projects without C# ignore this file.
//
//   var ai = CavRuntime.Shared;
//   await ai.Ensure("smollm-135m");
//   var reply = await ai.Chat("smollm-135m", "Hello!").OnText(piece => label.Text += piece);
//   GD.Print(reply.Text);
//
// The calls are described in the editor's class reference (CavRuntime, CavTask). Call from the
// main thread; an await goes on there.
//
// SPDX-License-Identifier: Apache-2.0
#nullable enable
using System;
using System.Runtime.CompilerServices;
using System.Threading;
using System.Threading.Tasks;
using Godot;
using Godot.Collections;

namespace BitLakeLab.Cav;

/// <summary>A call that failed. <see cref="Code"/> is the runtime's, such as "MESH-E-NO-SPACE".</summary>
public sealed class CavException : Exception
{
    public CavException(string code, string message) : base(message) => Code = code;

    public string Code { get; }
    public bool IsCancelled => Code == "MESH-E-CANCELLED";
}

/// <summary>The runtime: models made ready on the player's machine and run there.</summary>
public sealed class CavRuntime
{
    private static CavRuntime? _shared;

    /// <summary>The Godot object, for what this class does not cover.</summary>
    public RefCounted Native { get; }

    /// <summary>A runtime of its own. Most games use <see cref="Shared"/>.</summary>
    public CavRuntime() : this(Create()) { }

    private CavRuntime(RefCounted native) => Native = native;

    private static RefCounted Create() => ClassDB.Instantiate("CavRuntime").As<RefCounted>()
        ?? throw new CavException("MESH-E-NO-RUNTIME", "the CAV Runtime extension is not loaded on this platform");

    // A static method, through an instance: Godot 4.3 has no other way.
    private static Variant Static(string method, params Variant[] args)
    {
        using var any = Create();
        return any.Call(method, args);
    }

    /// <summary>The runtime of the game, the one CavChat and CavDecision use. Set its properties
    /// before the first call.</summary>
    public static CavRuntime Shared => _shared ??= new CavRuntime(Static("shared").As<RefCounted>());

    public static bool IsAvailable => ClassDB.ClassExists("CavRuntime") && Static("is_available").AsBool();
    public static bool CanDecide => Static("can_decide").AsBool();
    public static string RuntimeVersion => Static("get_runtime_version").AsString();
    public static string SdkVersion => Static("get_sdk_version").AsString();

    /// <summary>A part of a message with an image (an Image, or a PNG, JPEG or WebP file's bytes).</summary>
    public static Dictionary ImagePart(Variant image) => Static("image_part", image).AsGodotDictionary();
    /// <summary>A part of a message with a WAV file.</summary>
    public static Dictionary AudioPart(byte[] wav) => Static("audio_part", wav).AsGodotDictionary();
    /// <summary>A message for <see cref="Chat"/>.</summary>
    public static Dictionary Message(string role, Variant content) => new() { ["role"] = role, ["content"] = content };

    public string DataDir { get => Native.Get("data_dir").AsString(); set => Native.Set("data_dir", value); }
    public string Catalog { get => Native.Get("catalog").AsString(); set => Native.Set("catalog", value); }
    public string Source { get => Native.Get("source").AsString(); set => Native.Set("source", value); }
    public string Token { get => Native.Get("token").AsString(); set => Native.Set("token", value); }
    public string[] Requires { get => Native.Get("requires").AsStringArray(); set => Native.Set("requires", value); }
    public string Gateway { get => Native.Get("gateway").AsString(); set => Native.Set("gateway", value); }
    public string GatewayToken { get => Native.Get("gateway_token").AsString(); set => Native.Set("gateway_token", value); }
    public string Preinstalled { get => Native.Get("preinstalled").AsString(); set => Native.Set("preinstalled", value); }

    private CavTask Start(string method, params Variant[] args) => new(Native.Call(method, args).As<RefCounted>());

    public CavTask Open() => Start("open");
    public CavTask Close() => Start("close");
    public CavTask Ensure(string model, Dictionary? options = null) => Start("ensure", model, options ?? new Dictionary());
    public CavTask ListCatalog() => Start("list_catalog");
    public CavTask ListSource() => Start("list_source");
    public CavTask ListInstalled() => Start("list_installed");
    public CavTask DeviceInfo() => Start("device_info");
    public CavTask License(string model) => Start("license", model);
    public CavTask ReadFile(string key) => Start("read_file", key);
    public CavTask Remove(string model) => Start("remove", model);
    public CavTask Unload(string model) => Start("unload", model);
    public CavTask ResetSession(string session) => Start("reset_session", session);

    /// <param name="messages">A question, an Array of messages or a whole request (a Dictionary).</param>
    public CavTask Chat(string model, Variant messages, Dictionary? options = null) =>
        Start("chat", model, messages, options ?? new Dictionary());
    public CavTask ChatOrEscalate(string local, string remote, Variant messages, double threshold = 0.5) =>
        Start("chat_or_escalate", local, remote, messages, threshold);
    public CavTask Decide(string model, Variant state, Dictionary questions, Godot.Collections.Array? images = null) =>
        Start("decide", model, state, questions, images ?? new Godot.Collections.Array());
    /// <param name="input">A text or an array of them.</param>
    public CavTask Embed(string model, Variant input) => Start("embed", model, input);
    public CavTask Transcribe(string model, byte[] wav, Dictionary? options = null) =>
        Start("transcribe", model, wav, options ?? new Dictionary());
    public CavTask Speak(string model, string text, string voice = "", double speed = 1.0) => Start("speak", model, text, voice, speed);
    public CavTask Segment(string model, Dictionary request) => Start("segment", model, request);
    public CavTask Infer(string model, Dictionary inputs) => Start("infer", model, inputs);
}

/// <summary>A call under way. <c>await</c> it for the same object with its result, or for a
/// <see cref="CavException"/>.</summary>
public sealed class CavTask
{
    private readonly TaskCompletionSource<CavTask> _done = new();

    /// <summary>The Godot object, with its signals.</summary>
    public RefCounted Native { get; }

    internal CavTask(RefCounted native)
    {
        Native = native;
        native.Connect("finished", Callable.From<RefCounted>(_ =>
        {
            if (native.Call("is_ok").AsBool()) _done.TrySetResult(this);
            else _done.TrySetException(new CavException(ErrorCode, ErrorMessage));
        }));
    }

    public TaskAwaiter<CavTask> GetAwaiter() => _done.Task.GetAwaiter();
    /// <summary>For Task.WhenAll and the like.</summary>
    public Task<CavTask> AsTask() => _done.Task;

    /// <summary>Receives the answer of a chat piece by piece.</summary>
    public CavTask OnText(Action<string> handler)
    {
        Native.Connect("text_received", Callable.From(handler));
        return this;
    }

    /// <summary>Receives {"phase", "done", "total"} while a model is made ready.</summary>
    public CavTask OnProgress(Action<Dictionary> handler)
    {
        Native.Connect("progress", Callable.From(handler));
        return this;
    }

    /// <summary>Stops the call when <paramref name="token"/> is cancelled, on the main thread.</summary>
    public CavTask CancelWith(CancellationToken token)
    {
        var stop = token.Register(() => Callable.From(Cancel).CallDeferred());
        _done.Task.ContinueWith(_ => stop.Dispose(), TaskScheduler.Default);
        return this;
    }

    public void Cancel() => Native.Call("cancel");
    public bool IsDone => Native.Call("is_done").AsBool();
    public bool IsCancelled => Native.Call("is_cancelled").AsBool();
    public string ErrorCode => Native.Get("error_code").AsString();
    public string ErrorMessage => Native.Get("error_message").AsString();
    public Dictionary Result => Native.Get("result").AsGodotDictionary();
    public string Json => Native.Get("json").AsString();
    public string Text => Native.Get("text").AsString();
    public Dictionary Answers => Native.Get("answers").AsGodotDictionary();
    public Godot.Collections.Array ToolCalls => Native.Get("tool_calls").AsGodotArray();
    public Array<float[]> Embeddings => Native.Get("embeddings").AsGodotArray<float[]>();
    public byte[] Audio => Native.Get("audio").AsByteArray();
}
