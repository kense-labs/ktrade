// Real writer and restart reader for the workspace persistence subprocess test.
import ktrade from "../..";
import std;
import os;

fn publish_workspace(path: const u8[:], generation: i64) {
    var state = kt_store::PersistedState { .. };
    state.grid_cols = (generation % 4 + 1) as i32;
    state.dark_theme = generation % 2 == 0;
    var drawings = kt_draw::DrawingStore { .. };
    for i in 0..16 {
        var item = kt_draw::Drawing { id: generation * 100 + i, anchor_count: 2, .. };
        item.kind_id.append("callout");
        item.text.append(str("Saved \"", generation, "\"\n交易"));
        item.anchors[0] = kt_draw::DrawingAnchor { time_ms: generation, price: 24.5 };
        item.anchors[1] = kt_draw::DrawingAnchor { time_ms: generation + 1, price: 25.0 };
        assert(kt_draw::store_add(drawings, item) == item.id);
    }
    assert(kt_store::save_workspace_atomic(path, state, drawings));
}

fn read_generation(path: const u8[:]) -> i64 {
    var state = kt_store::PersistedState { .. };
    var drawings = kt_draw::DrawingStore { .. };
    assert(kt_store::load_workspace_file(path, state, drawings));
    assert(drawings.items.len == 16);
    let generation = drawings.items[0].anchors[0].time_ms;
    assert(generation > 0);
    assert(state.grid_cols == generation % 4 + 1);
    assert(state.dark_theme == (generation % 2 == 0));
    for i in 0..drawings.items.len {
        let item = drawings.items[i];
        assert(item.id == generation * 100 + i);
        assert(item.text[..] == str("Saved \"", generation, "\"\n交易"));
        assert(item.anchors[0].time_ms == generation && item.anchors[1].time_ms == generation + 1);
    }
    generation
}

fn main() {
    let argv = args();
    if argv.len != 3 { exit(2); }
    let path = argv[2];
    if argv[1] == "write" {
        publish_workspace(path, 1);
        write_stdout("ready\n");
        var generation: i64 = 2;
        loop {
            publish_workspace(path, generation);
            generation += 1;
        }
    } else if argv[1] == "read" {
        write_stdout(str(read_generation(path), "\n"));
    } else if argv[1] == "observe" {
        let first = read_generation(path);
        var last = first;
        for i in 0..100 {
            let next = read_generation(path);
            assert(next >= last);
            last = next;
        }
        write_stdout(str(first, " ", last, "\n"));
    } else if argv[1] == "resume" {
        let next = read_generation(path) + 1;
        publish_workspace(path, next);
        assert(read_generation(path) == next);
        write_stdout(str(next, "\n"));
    } else { exit(2); }
}
