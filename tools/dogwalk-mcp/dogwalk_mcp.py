#!/usr/bin/env python3
"""
dogwalk-mcp — 带狗去（DogWalk）伴随开源本地 MCP Server（纯 Python 标准库，零外部依赖）

用法：
  python3 dogwalk_mcp.py /path/to/DogWalk-Agent
  或通过环境变量：DOGWALK_AGENT_DIR=/path/to/DogWalk-Agent python3 dogwalk_mcp.py

安全边界：
  - 所有查询工具只读访问同步目录。
  - 写入工具 `propose_entry` 与 `propose_ui_layout` 仅向 `inbox/<uuid>.json` 写入草案，Agent 永远不能直接修改主库。
"""

import json
import os
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional


class DogWalkRepository:
    def __init__(self, root: Path):
        self.root = root.expanduser().resolve()

    def _read_json(self, rel: str, default: Any = None) -> Any:
        p = self.root / rel
        if not p.exists():
            return default
        return json.loads(p.read_text(encoding="utf-8"))

    def _read_text(self, rel: str) -> Optional[str]:
        p = self.root / rel
        if not p.exists():
            return None
        return p.read_text(encoding="utf-8")

    def manifest(self) -> Dict[str, Any]:
        return self._read_json("manifest.json", {"error": f"目录 {self.root} 中尚未找到 manifest.json"})

    def list_dogs(self) -> List[Dict[str, Any]]:
        return self._read_json("dogs.json", [])

    def list_walks(self, limit: int = 20, city: Optional[str] = None, walker: Optional[str] = None) -> List[Dict[str, Any]]:
        idx = self._read_json("index.json", {"walks": []})
        walks = idx.get("walks", [])
        if city:
            walks = [w for w in walks if city.lower() in (w.get("cityName") or "").lower()]
        if walker:
            walks = [w for w in walks if walker.lower() in (w.get("walkerName") or "").lower()]
        return walks[: max(1, min(limit, 200))]

    def get_walk(self, walk_id: str, include_markdown: bool = True) -> Dict[str, Any]:
        idx = self._read_json("index.json", {"walks": []})
        for entry in idx.get("walks", []):
            if str(entry.get("walkID", "")).lower() == walk_id.lower():
                data = self._read_json(entry["jsonPath"], {})
                if include_markdown and entry.get("markdownPath"):
                    data["markdownSummary"] = self._read_text(entry["markdownPath"])
                return data
        return {"error": f"未找到 walkID={walk_id}"}

    def get_stats(self, days: int = 14) -> Dict[str, Any]:
        daily = self._read_json("stats/daily.json", [])[: max(1, min(days, 365))]
        return {
            "manifest": self.manifest(),
            "daysReturned": len(daily),
            "daily": daily,
            "totals": {
                "walks": sum(d.get("walkCount", 0) for d in daily),
                "activeMinutes": round(sum(d.get("totalActiveSeconds", 0) for d in daily) / 60.0, 1),
                "distanceKm": round(sum(d.get("totalDistanceMeters", 0.0) for d in daily) / 1000.0, 2),
                "peeCount": sum(d.get("peeCount", 0) for d in daily),
                "poopCount": sum(d.get("poopCount", 0) for d in daily),
            },
        }

    def list_places(self) -> List[Dict[str, Any]]:
        return self._read_json("places.json", [])

    def list_trips(self) -> List[Dict[str, Any]]:
        trips_dir = self.root / "trips"
        if not trips_dir.exists():
            return []
        result = []
        for f in sorted(trips_dir.glob("*.json")):
            try:
                result.append(json.loads(f.read_text(encoding="utf-8")))
            except Exception:
                continue
        result.sort(key=lambda t: t.get("startDate", ""), reverse=True)
        return result

    def get_social_progress(self) -> Dict[str, Any]:
        payload = self._read_json("socialization.json", {"items": [], "exposures": []})
        items = payload.get("items", [])
        exposures = payload.get("exposures", [])
        pos_counts: Dict[str, int] = {}
        for exp in exposures:
            if exp.get("reaction") in ("calm", "curious"):
                key = str(exp.get("itemID", ""))
                pos_counts[key] = pos_counts.get(key, 0) + 1
        completed = [i["title"] for i in items if pos_counts.get(str(i["id"]), 0) >= 3]
        pending = [i["title"] for i in items if pos_counts.get(str(i["id"]), 0) < 3]
        return {
            "totalItems": len(items),
            "completedCount": len(completed),
            "completedTitles": completed,
            "pendingSample": pending[:20],
            "recentExposures": exposures[:15],
        }

    def search_walks(self, query: str, limit: int = 15) -> List[Dict[str, Any]]:
        q = query.strip().lower()
        if not q:
            return self.list_walks(limit=limit)
        idx = self._read_json("index.json", {"walks": []})
        matches = []
        for entry in idx.get("walks", []):
            md = self._read_text(entry.get("markdownPath", "")) or ""
            haystack = " ".join([
                str(entry.get("placeName") or ""),
                str(entry.get("cityName") or ""),
                str(entry.get("walkerName") or ""),
                md,
            ]).lower()
            if q in haystack:
                matches.append(entry)
                if len(matches) >= limit:
                    break
        return matches

    def get_ui_layout(self) -> Dict[str, Any]:
        current = self._read_json("ui_layout.json", None)
        return {
            "currentLayout": current,
            "supportedThemes": ["sunlitMeadow", "oatLatte", "ultraNight", "sunsetCoast"],
            "supportedCornerStyles": ["compact", "cozy", "plush"],
            "supportedPhoneHomeModules": [
                "greetingHeader",
                "weatherPawTip",
                "agentBriefing",
                "todayProgressHero",
                "quickActions",
                "standalonePotty",
                "weeklyOverviewMini",
                "recentWalks",
            ],
            "supportedWatchQuickButtons": ["pee", "poop", "social", "water"],
            "supportedWatchMetrics": ["duration", "distance", "puppyCap", "heartRate"],
        }

    def propose_ui_layout(
        self,
        proposed_by: str = "Agent",
        reason: Optional[str] = None,
        theme: Optional[str] = None,
        corner_style: Optional[str] = None,
        custom_greeting: Optional[str] = None,
        briefing_title: Optional[str] = None,
        briefing_message: Optional[str] = None,
        briefing_badge: Optional[str] = None,
        phone_home_modules: Optional[List[Dict[str, Any]]] = None,
        watch_default_page: Optional[int] = None,
        watch_quick_buttons: Optional[List[str]] = None,
        watch_quick_social_titles: Optional[List[str]] = None,
        watch_idle_tip: Optional[str] = None,
    ) -> Dict[str, Any]:
        now = datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
        base = self._read_json("ui_layout.json", None) or {
            "schemaVersion": "1.0",
            "theme": "sunlitMeadow",
            "cornerStyle": "cozy",
            "phoneHomeModules": [
                {"kind": m, "enabled": True}
                for m in [
                    "greetingHeader", "weatherPawTip", "agentBriefing",
                    "todayProgressHero", "quickActions", "standalonePotty",
                    "weeklyOverviewMini", "recentWalks",
                ]
            ],
            "watchLayout": {
                "defaultActivePage": 1,
                "quickButtons": ["pee", "poop", "social"],
                "quickSocialTitles": ["小型犬", "大型犬", "电动车", "小孩", "汽车近距离经过", "草地", "乘电梯", "外卖骑手"],
                "primaryMetrics": ["duration", "distance", "puppyCap"],
            },
            "updatedAt": now,
        }
        if theme:
            base["theme"] = theme
        if corner_style:
            base["cornerStyle"] = corner_style
        if custom_greeting is not None:
            base["customGreeting"] = custom_greeting
        if briefing_title and briefing_message:
            base["agentBriefing"] = {
                "title": briefing_title,
                "message": briefing_message,
                "badge": briefing_badge,
                "updatedBy": proposed_by,
                "updatedAt": now,
            }
        if phone_home_modules is not None:
            base["phoneHomeModules"] = phone_home_modules

        wl = base.setdefault("watchLayout", {})
        if watch_default_page is not None:
            wl["defaultActivePage"] = max(0, min(2, int(watch_default_page)))
        if watch_quick_buttons is not None:
            wl["quickButtons"] = watch_quick_buttons
        if watch_quick_social_titles is not None:
            wl["quickSocialTitles"] = watch_quick_social_titles
        if watch_idle_tip is not None:
            wl["idleTipText"] = watch_idle_tip
        base["updatedAt"] = now

        inbox = self.root / "inbox"
        inbox.mkdir(parents=True, exist_ok=True)
        pid = str(uuid.uuid4())
        proposal = {
            "id": pid,
            "createdAt": now,
            "proposedBy": proposed_by,
            "kind": "uiLayout",
            "text": reason or "调整手机首页与手表界面编排",
            "uiLayout": base,
            "timestamp": now,
        }
        tmp = inbox / f".{pid}.tmp"
        dst = inbox / f"{pid}.json"
        tmp.write_text(json.dumps(proposal, ensure_ascii=False, indent=2), encoding="utf-8")
        tmp.replace(dst)
        return {
            "status": "queued_for_user_approval",
            "proposalID": pid,
            "path": str(dst),
            "note": "已投递声明式界面编排草案至 inbox/，用户在「设置 → Agent 开放读取」点采纳后将同时更新 iPhone 首页与 Apple Watch 布局。",
        }

    def propose_entry(
        self,
        kind: str,
        proposed_by: str,
        text: Optional[str] = None,
        event_type: Optional[str] = None,
        stool_score: Optional[int] = None,
        weight_kg: Optional[float] = None,
        dog_id: Optional[str] = None,
        walk_id: Optional[str] = None,
        trip_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        if kind not in ("walkEvent", "weight", "tripNote", "walkNote"):
            return {"error": f"不支持的 kind: {kind}"}
        inbox = self.root / "inbox"
        inbox.mkdir(parents=True, exist_ok=True)
        now = datetime.now(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
        pid = str(uuid.uuid4())
        proposal: Dict[str, Any] = {
            "id": pid,
            "createdAt": now,
            "proposedBy": proposed_by,
            "kind": kind,
            "timestamp": now,
        }
        if dog_id:
            proposal["dogID"] = dog_id
        if walk_id:
            proposal["walkID"] = walk_id
        if trip_id:
            proposal["tripID"] = trip_id
        if event_type:
            proposal["eventType"] = event_type
        if stool_score is not None:
            proposal["stoolScore"] = int(stool_score)
        if weight_kg is not None:
            proposal["weightKg"] = float(weight_kg)
        if text:
            proposal["text"] = text

        tmp = inbox / f".{pid}.tmp"
        dst = inbox / f"{pid}.json"
        tmp.write_text(json.dumps(proposal, ensure_ascii=False, indent=2), encoding="utf-8")
        tmp.replace(dst)
        return {
            "status": "queued_for_user_approval",
            "proposalID": pid,
            "path": str(dst),
            "note": "已投递至 inbox/，将在用户打开「带狗去 → 设置 → Agent 开放读取」确认后入库。",
        }


TOOLS = [
    {
        "name": "list_dogs",
        "description": "列出所有狗狗档案（姓名、品种、生日、能量等级）。",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "list_walks",
        "description": "按时间倒序列出遛狗记录索引，可按城市或遛狗人过滤。",
        "inputSchema": {
            "type": "object",
            "properties": {
                "limit": {"type": "integer", "default": 20},
                "city": {"type": "string"},
                "walker": {"type": "string"},
            },
        },
    },
    {
        "name": "get_walk",
        "description": "按 walkID 读取单次遛狗的完整 JSON 与 Markdown 摘要（轨迹已按用户隐私设置脱敏）。",
        "inputSchema": {
            "type": "object",
            "properties": {
                "walk_id": {"type": "string"},
                "include_markdown": {"type": "boolean", "default": True},
            },
            "required": ["walk_id"],
        },
    },
    {
        "name": "get_stats",
        "description": "读取最近 N 天的每日遛狗统计与汇总（次数、时长、距离、尿尿与便便次数）。",
        "inputSchema": {
            "type": "object",
            "properties": {"days": {"type": "integer", "default": 14}},
        },
    },
    {
        "name": "list_places",
        "description": "列出带狗狗去过的常去地点聚类统计（去过次数、最近日期、累计里程）。",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "list_trips",
        "description": "列出所有狗狗旅行日记与每日文字记录。",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "get_social_progress",
        "description": "查看狗狗社会化清单达标进度（每项 3 次正向接触达标）与近期接触记录。",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "search_walks",
        "description": "按地点名、城市、遛狗人或备注关键词检索遛狗记录。",
        "inputSchema": {
            "type": "object",
            "properties": {
                "query": {"type": "string"},
                "limit": {"type": "integer", "default": 15},
            },
            "required": ["query"],
        },
    },
    {
        "name": "get_ui_layout",
        "description": "读取当前 iPhone 首页与 Apple Watch 的声明式界面布局、主题及全部支持编排的模块列表。",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "propose_ui_layout",
        "description": "向 inbox/ 提交声明式界面编排草案（修改主题、iPhone 首页模块顺序、Agent 每日贴士卡、Watch 快捷按钮与手表置顶社会化项），须经用户确认生效。",
        "inputSchema": {
            "type": "object",
            "properties": {
                "proposed_by": {"type": "string", "default": "Agent"},
                "reason": {"type": "string"},
                "theme": {"type": "string", "enum": ["sunlitMeadow", "oatLatte", "ultraNight", "sunsetCoast"]},
                "corner_style": {"type": "string", "enum": ["compact", "cozy", "plush"]},
                "custom_greeting": {"type": "string"},
                "briefing_title": {"type": "string"},
                "briefing_message": {"type": "string"},
                "briefing_badge": {"type": "string"},
                "phone_home_modules": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "properties": {
                            "kind": {"type": "string"},
                            "enabled": {"type": "boolean"},
                        },
                        "required": ["kind", "enabled"],
                    },
                },
                "watch_default_page": {"type": "integer", "minimum": 0, "maximum": 2},
                "watch_quick_buttons": {"type": "array", "items": {"type": "string"}},
                "watch_quick_social_titles": {"type": "array", "items": {"type": "string"}},
                "watch_idle_tip": {"type": "string"},
            },
        },
    },
    {
        "name": "propose_entry",
        "description": "向 inbox/ 投递一条写入提议草案（不会直接修改 App 主库，必须经用户在 App 内确认）。",
        "inputSchema": {
            "type": "object",
            "properties": {
                "kind": {"type": "string", "enum": ["walkEvent", "weight", "tripNote", "walkNote"]},
                "proposed_by": {"type": "string", "default": "Agent"},
                "text": {"type": "string"},
                "event_type": {"type": "string", "enum": ["pee", "poop", "social", "note"]},
                "stool_score": {"type": "integer", "minimum": 1, "maximum": 7},
                "weight_kg": {"type": "number"},
                "dog_id": {"type": "string"},
                "walk_id": {"type": "string"},
                "trip_id": {"type": "string"},
            },
            "required": ["kind"],
        },
    },
]


def handle_request(repo: DogWalkRepository, req: Dict[str, Any]) -> Optional[Dict[str, Any]]:
    method = req.get("method")
    req_id = req.get("id")
    params = req.get("params") or {}

    if method == "notifications/initialized":
        return None

    if method == "initialize":
        return {
            "jsonrpc": "2.0",
            "id": req_id,
            "result": {
                "protocolVersion": "2024-11-05",
                "capabilities": {"tools": {}},
                "serverInfo": {"name": "dogwalk-mcp", "version": "1.0.0"},
            },
        }

    if method == "tools/list":
        return {"jsonrpc": "2.0", "id": req_id, "result": {"tools": TOOLS}}

    if method == "tools/call":
        name = params.get("name")
        args = params.get("arguments") or {}
        try:
            if name == "list_dogs":
                out = repo.list_dogs()
            elif name == "list_walks":
                out = repo.list_walks(limit=int(args.get("limit", 20)), city=args.get("city"), walker=args.get("walker"))
            elif name == "get_walk":
                out = repo.get_walk(walk_id=args["walk_id"], include_markdown=bool(args.get("include_markdown", True)))
            elif name == "get_stats":
                out = repo.get_stats(days=int(args.get("days", 14)))
            elif name == "list_places":
                out = repo.list_places()
            elif name == "list_trips":
                out = repo.list_trips()
            elif name == "get_social_progress":
                out = repo.get_social_progress()
            elif name == "search_walks":
                out = repo.search_walks(query=args.get("query", ""), limit=int(args.get("limit", 15)))
            elif name == "get_ui_layout":
                out = repo.get_ui_layout()
            elif name == "propose_ui_layout":
                out = repo.propose_ui_layout(
                    proposed_by=args.get("proposed_by", "Agent"),
                    reason=args.get("reason"),
                    theme=args.get("theme"),
                    corner_style=args.get("corner_style"),
                    custom_greeting=args.get("custom_greeting"),
                    briefing_title=args.get("briefing_title"),
                    briefing_message=args.get("briefing_message"),
                    briefing_badge=args.get("briefing_badge"),
                    phone_home_modules=args.get("phone_home_modules"),
                    watch_default_page=args.get("watch_default_page"),
                    watch_quick_buttons=args.get("watch_quick_buttons"),
                    watch_quick_social_titles=args.get("watch_quick_social_titles"),
                    watch_idle_tip=args.get("watch_idle_tip"),
                )
            elif name == "propose_entry":
                out = repo.propose_entry(
                    kind=args["kind"],
                    proposed_by=args.get("proposed_by", "Agent"),
                    text=args.get("text"),
                    event_type=args.get("event_type"),
                    stool_score=args.get("stool_score"),
                    weight_kg=args.get("weight_kg"),
                    dog_id=args.get("dog_id"),
                    walk_id=args.get("walk_id"),
                    trip_id=args.get("trip_id"),
                )
            else:
                return {"jsonrpc": "2.0", "id": req_id, "error": {"code": -32601, "message": f"Unknown tool: {name}"}}

            return {
                "jsonrpc": "2.0",
                "id": req_id,
                "result": {
                    "content": [{"type": "text", "text": json.dumps(out, ensure_ascii=False, indent=2)}]
                },
            }
        except Exception as exc:
            return {
                "jsonrpc": "2.0",
                "id": req_id,
                "result": {
                    "isError": True,
                    "content": [{"type": "text", "text": f"工具执行失败: {exc}"}],
                },
            }

    if req_id is None:
        return None
    return {"jsonrpc": "2.0", "id": req_id, "error": {"code": -32601, "message": f"Method not found: {method}"}}


def main() -> None:
    folder = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("DOGWALK_AGENT_DIR", "")
    if not folder:
        sys.stderr.write("Usage: dogwalk_mcp.py <DogWalk-Agent-folder>\n")
        sys.exit(2)

    repo = DogWalkRepository(Path(folder))
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except json.JSONDecodeError:
            continue
        resp = handle_request(repo, req)
        if resp is not None:
            sys.stdout.write(json.dumps(resp, ensure_ascii=False) + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
