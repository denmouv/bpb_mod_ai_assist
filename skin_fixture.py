"""生成隔离控件。显式指定个人资源目录时只在测试临时目录引用对应美术，不读取游戏代码。"""

import os
from pathlib import Path
import re
import shutil


def prepare(root: Path):
    interface = root / "Interface"
    interface.mkdir()
    for name, kind in [("action", "Button"), ("close", "TextureButton")]:
        (root / f"{name}.gd").write_text(
            f"""extends {kind}
export var localized = true
export var translationKey = "test"
var clicks = 0
var hovers = 0

func _ready():
    connect("pressed", self, "_click")
    connect("mouse_entered", self, "_hover")

func _click():
    clicks += 1

func _hover():
    hovers += 1
""",
            encoding="utf8",
        )
    assets = os.getenv("BPB_ASSIST_ART_ROOT")
    if assets:
        _private_theme(Path(assets), root)
    else:
        _synthetic_fixture(root)


def _synthetic_fixture(root):
    # 无游戏的单元测试仅验证原控件连接、字体和节点引用，不做画面验收。
    shutil.copy(os.getenv("BPB_TEST_FONT", "C:/Windows/Fonts/simhei.ttf"), root / "test.ttf")
    shutil.copy(root / "test.ttf", root / "title.ttf")
    (root / "Interface/ScrollbarTheme.tres").write_text(
        '[gd_resource type="Theme" format=2]\n[resource]\n', encoding="utf8"
    )
    (root / "Interface/PatchNotes.tscn").write_text(
        """[gd_scene format=2]
[sub_resource type="GradientTexture" id=1]
[node name="Root" type="Node2D"]
[node name="Sheet" type="Sprite" parent="."]
texture = SubResource( 1 )
rotation = 1.5708
[node name="Label4" type="Label" parent="."]
custom_colors/font_color = Color( 0.24, 0.15, 0.11, 1 )
""",
        encoding="utf8",
    )
    (root / "Interface/PopupMessage.tscn").write_text(
        """[gd_scene format=2]
[ext_resource path="res://close.gd" type="Script" id=1]
[sub_resource type="GradientTexture" id=1]
[node name="Panel" type="Node2D"]
[node name="Label" type="Control" parent="."]
[node name="Sheet" type="NinePatchRect" parent="Label"]
patch_margin_left = 12
[node name="CloseButton" type="TextureButton" parent="."]
script = ExtResource( 1 )
texture_normal = SubResource( 1 )
texture_hover = SubResource( 1 )
expand = true
margin_right = 37
margin_bottom = 37
""",
        encoding="utf8",
    )
    (root / "Options.tscn").write_text(
        """[gd_scene format=2]
[ext_resource path="res://action.gd" type="Script" id=1]
[ext_resource path="res://test.ttf" type="DynamicFontData" id=2]
[sub_resource type="DynamicFont" id=1]
font_data = ExtResource( 2 )
size = 26
outline_size = 3
[sub_resource type="StyleBoxEmpty" id=2]
[sub_resource type="GradientTexture" id=3]
[node name="Options" type="Node2D"]
[node name="Sheet" type="Control" parent="."]
[node name="Header" type="Label" parent="Sheet"]
custom_fonts/font = SubResource( 1 )
[node name="Divider1" type="Sprite" parent="Sheet"]
texture = SubResource( 3 )
[node name="CreditsButton" type="Button" parent="Sheet"]
flat = true
script = ExtResource( 1 )
custom_fonts/font = SubResource( 1 )
custom_styles/focus = SubResource( 2 )
custom_colors/font_color_hover = Color( 1, 0.9, 0.2, 1 )
""",
        encoding="utf8",
    )


def _private_theme(source: Path, root: Path):
    # 原版资源仅在 TemporaryDirectory 内参与隔离渲染。严格限定可读取的资源和场景节点。
    def copy(relative, target=None):
        path = root / (target or relative)
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source / relative, path)

    for name in [
        "Interface/Options/OptionsSheet.png",
        "Interface/PopupBox.png",
        "Interface/CombatLog/CloseButton.png",
        "Interface/CombatLog/CloseButton_hovered.png",
        "Assets/Divider1.png",
        "Interface/VScrollbar.png",
        "Interface/VScrollbar_grabber.png",
    ]:
        relative = name + ".import"
        copy(relative)
        metadata = (source / relative).read_text(encoding="utf8")
        path = re.search(r'^path="res://(\.import/[^"/\\]+\.stex)"', metadata, re.M)
        if not path:
            raise ValueError(relative)
        copy(path.group(1))
    for name in [
        "Interface/ScrollbarTheme.tres",
        "Interface/EmptyStylebox.tres",
        "Interface/Options/OptionsFont.tres",
        "Assets/Fonts/LibreBaskerville-Regular.ttf",
        "Assets/Fonts/GlassAntiqua-Regular.ttf",
    ]:
        copy(name)
    copy("Assets/Fonts/Localized/NotoSansSC-Regular_.otf", "test.otf")
    copy("Assets/Fonts/Localized/ChineseDisplay-Regular.ttf", "title.ttf")

    def selected(scene, resource_ids, nodes, font=False):
        raw = (source / scene).read_text(encoding="utf8")
        items = ["[gd_scene format=2]"]
        for key in resource_ids:
            items.append(re.search(rf"^\[ext_resource .* id={key}\]$", raw, re.M)[0])
        items += [
            '[ext_resource path="res://action.gd" type="Script" id=100]',
            '[ext_resource path="res://close.gd" type="Script" id=101]',
        ]
        if font:
            items.append(
                re.search(r'\[sub_resource type="DynamicFont" id=209\].*?\n\n', raw, re.S)[0]
            )
        items.append('[node name="Root" type="Node2D"]')
        items.append(
            '[node name="Sheet" type="Control" parent="."]'
            if font
            else '[node name="Label" type="Control" parent="."]'
        )
        for key in nodes:
            part = re.search(rf'^\[node name="{key}"[^\n]+\n.*?(?=\n\n)', raw, re.S | re.M)[0]
            items.append(
                "\n".join(
                    line
                    for line in part.splitlines()
                    if not line.startswith(("script =", "translationKey ="))
                    and (key != "Label4" or line.startswith(("[node ", "custom_colors/font_color =")))
                )
            )
            if key in {"CloseButton", "CreditsButton"}:
                items.append(
                    "script = ExtResource( %d )" % (100 if key == "CreditsButton" else 101)
                )
        return "\n".join(items) + "\n"

    (root / "Interface/PopupMessage.tscn").write_text(
        selected("Interface/PopupMessage.tscn", [2, 3, 4], ["Sheet", "CloseButton"]),
        encoding="utf8",
    )
    (root / "Interface/PatchNotes.tscn").write_text(
        selected("Interface/PatchNotes.tscn", [4], ["Sheet", "Label4"]),
        encoding="utf8",
    )
    (root / "Options.tscn").write_text(
        selected(
            "Interface/Options/Options.tscn",
            [2, 9, 10, 23],
            ["Divider1", "Header", "CreditsButton"],
            True,
        ),
        encoding="utf8",
    )
