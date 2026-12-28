// The C# side of the addon with a real model. Copy addons/ here, then:
//   godot --headless --path tests/csharp --build-solutions --quit
//   godot --headless --path tests/csharp
using System;
using System.Collections.Generic;
using System.Threading;
using BitLakeLab.Cav;
using Godot;

public partial class Main : Node
{
    private int _failed;

    private void Check(bool ok, string what)
    {
        GD.Print(ok ? "ok      " : "FAILED  ", what);
        if (!ok) _failed++;
    }

    public override async void _Ready()
    {
        try
        {
            var model = OS.GetEnvironment("CAV_RUNTIME_TEST_MODEL") is { Length: > 0 } m ? m : "smollm-135m";
            Check(CavRuntime.IsAvailable, $"runtime {CavRuntime.RuntimeVersion}, SDK {CavRuntime.SdkVersion}");
            var ai = CavRuntime.Shared;
            if (OS.GetEnvironment("CAV_RUNTIME_TEST_DATA") is { Length: > 0 } data) ai.DataDir = data + "/models";
            var phases = new HashSet<string>();
            await ai.Ensure(model).OnProgress(e => phases.Add(e["phase"].AsString()));
            Check(phases.Contains("load"), "ensure tells its progress");

            var heard = "";
            var reply = await ai.Chat(model, "Say hello.", new() { ["max_tokens"] = 12 }).OnText(p => heard += p);
            Check(reply.Text != "" && reply.Text == heard, $"chat: {reply.Text}");

            var judged = await ai.Decide(model, "The player draws a sword.", new()
            {
                ["alarmed"] = new Godot.Collections.Dictionary { ["type"] = "noul", ["instructions"] = "Is the guard alarmed?" },
            });
            var yes = judged.Answers["alarmed"].AsGodotDictionary()["noul"].AsDouble();
            Check(yes is >= 0 and <= 1, $"decide: {yes}");

            using var cts = new CancellationTokenSource();
            var pieces = 0;
            var story = await ai.Chat(model, "Tell me a long story.", new() { ["max_tokens"] = 400 })
                .OnText(_ => { if (++pieces == 3) cts.Cancel(); }).CancelWith(cts.Token);
            Check(story.IsCancelled && story.Text != "", "a CancellationToken stops it");

            try
            {
                await ai.Ensure("no-such-model-anywhere");
                Check(false, "an unknown model throws");
            }
            catch (CavException e)
            {
                Check(e.Code == "MESH-E-NOT-FOUND", $"an unknown model throws: {e.Message}");
            }

            // The nodes, which are scripts of GDScript.
            var npc = (Node)GD.Load<GDScript>("res://addons/cav_runtime/nodes/cav_chat.gd").New();
            npc.Set("model", model);
            npc.Set("max_tokens", 8);
            AddChild(npc);
            npc.Call("say", "Hello");
            var said = await ToSignal(npc, "replied");
            Check(said[0].AsString() != "", $"CavChat: {said[0]}");
            await ai.Close();
        }
        catch (Exception e)
        {
            GD.PrintErr(e);
            _failed++;
        }
        GD.Print(_failed == 0 ? "all ok" : $"{_failed} failed");
        GetTree().Quit(_failed == 0 ? 0 : 1);
    }
}
