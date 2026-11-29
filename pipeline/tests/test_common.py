import json

from pipeline.common import is_number, write_json_atomic, write_text_atomic


def test_is_number():
    assert is_number(1) and is_number(1.5)
    assert not is_number(True) and not is_number("1") and not is_number(None)


def test_atomic_writes_make_parents_and_leave_no_temp_file(tmp_path):
    write_text_atomic(tmp_path / "a" / "b.txt", "x")
    write_json_atomic(tmp_path / "c" / "d.json", {"b": 1, "a": "é"}, sort_keys=True)
    assert (tmp_path / "a" / "b.txt").read_text(encoding="utf-8") == "x"
    assert (tmp_path / "c" / "d.json").read_text(encoding="utf-8") == json.dumps(
        {"a": "é", "b": 1}, indent=1, ensure_ascii=False)
    assert not list(tmp_path.rglob("*.tmp"))
