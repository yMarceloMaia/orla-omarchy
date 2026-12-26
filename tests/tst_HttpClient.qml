import QtQuick
import QtTest
import "../plugins/http/Code.js" as Code
import "../plugins/http/Model.js" as Model

TestCase {
    name: "HttpClient"
    readonly property var colors: ({key: "#1", string: "#2", number: "#3", word: "#4", variable: "#5", comment: "#6"})

    function test_json_keeps_what_a_parser_would_lose() {
        const text = '{"10":1,"2":12345678901234567890,"a":{},"n":1.0,"v":{{id}},"list":[1,{"x y":[]}],"a":null}';
        compare(Code.formatJson(text), '{\n  "10": 1,\n  "2": 12345678901234567890,\n  "a": {},\n  "n": 1.0,\n  "v": {{id}},\n  "list": [\n    1,\n    {\n      "x y": []\n    }\n  ],\n  "a": null\n}');
        compare(Code.formatJson(Code.formatJson(text)), Code.formatJson(text));
    }
    function test_json_paths_and_folding() {
        const lines = Code.jsonLines('{"data":{"items":[{"id":7,"odd key":"a\\"b"},2]}}');
        const at = key => lines.findIndex(line => line.key === key);
        compare(Code.pathOf(lines, at('"id"')), "data.items[0].id");
        compare(Code.pathOf(lines, at('"odd key"')), 'data.items[0]["odd key"]');
        compare(Code.plainValue(lines, at('"odd key"')), 'a"b');
        compare(JSON.parse(Code.plainValue(lines, at('"items"')))[1], 2);
        compare(Code.visible(lines, {[at('"data"')]: true}).length, 2 + 1);
    }
    function test_json_check() {
        compare(Code.checkJson('{"a": {{x}}, "b": "{{y}}"}'), "");
        compare(Code.checkJson('{"a": 1,\n "b" 2}'), "Invalid JSON at line 2, column 6");
        compare(Code.checkJson('[1, 2'), "Invalid JSON at the end");
        compare(Code.checkJson('[1,]'), "Invalid JSON at line 1, column 4");
    }
    function test_markup_is_escaped() {
        const out = Code.highlight('<img src="http://x">{{a}}', "xml", colors);
        verify(!/<(?!\/?font)/.test(out));
        verify(Code.highlight('"<b>": 1', "json", colors).includes('<font color="#1">"&lt;b&gt;"</font>'));
        compare(Code.safeHtml('<p onclick="x">hi<img src="http://x/y"><script>1</script><a href="http://z">z</a></p>'), "<p>hi<a>z</a></p>");
        verify(!/<\w+[^>]/.test(Code.safeHtml('<p <img src="http://x">').replace(/<p>/g, "")));
        compare(Code.formatXml("<a><b>1</b><c/><d><e></e></d></a>"), "<a>\n  <b>1</b>\n  <c/>\n  <d>\n    <e></e>\n  </d>\n</a>");
    }

    function sample() {
        const doc = Model.workspace("W");
        const one = Model.folder("One"), two = Model.folder("Two", one.id);
        doc.items.push(one, two, Model.request({id: "r1", name: "List", parent: one.id, url: "/users"}), Model.request({id: "r2", name: "Save", method: "POST", parent: two.id, url: "/users/:id/{part}"}));
        return {doc, one, two};
    }
    function test_tree_and_moves() {
        const {doc, one, two} = sample();
        compare(Model.tree(doc).map(row => row.name + row.depth).join(), "One0,Two1,Save2,List1");
        compare(Model.tree(doc, "post users").map(row => row.name).join(), "Save");
        verify(!Model.move(doc, one.id, two.id, "inside"));
        verify(Model.move(doc, "r2", "r1", "before"));
        compare(Model.sequence(doc, one.id).map(item => item.name).join(), "Save,List");
        verify(Model.move(doc, "r1", two.id, "inside"));
        compare(Model.chain(doc, Model.find(doc, "r1")).map(item => item.name).join(), "One,Two");
        const copy = Model.duplicate(doc, one.id);
        compare(Model.branch(doc, copy).length, 4);
        compare(new Set(doc.items.map(item => item.id)).size, doc.items.length);
    }
    function test_path_parameters() {
        compare(Model.pathNames("{{baseUrl}}/a/:id/{part}/x:y?z=/:no").join(), "id,part");
        compare(Model.pathNames("http://localhost:3000/v1").join(), "");
        const {doc} = sample();
        const item = Model.find(doc, "r2");
        Model.syncPath(item);
        item.pathParams[0].value = "5";
        item.url = "/users/:id";
        verify(Model.syncPath(item));
        compare(item.pathParams.map(row => row.name + row.value).join(), "id5");
    }
    function test_normalize_repairs() {
        const doc = Model.normalize({name: "X", items: [{id: "a", type: "folder", name: "A", parent: "a"}, {id: "b", type: "request", parent: "gone"}, {id: "d", type: "request", draft: true}], tabs: ["b", "zzz", "env:none"], tab: "zzz", environment: "none"});
        compare(doc.items.map(item => item.id + item.parent).join(), "a,b");
        compare(doc.tabs.join(), "b");
        compare(doc.tab, "b");
        compare(doc.environment, "");
    }
    function test_variables_hide_secrets() {
        const {doc, one} = sample();
        doc.baseUrl = "http://w";
        doc.environments[0].baseUrl = "http://e";
        one.variables = [{name: "accessToken", value: "@secret:1"}, {name: "n", value: "1"}];
        const found = Model.variables(doc, Model.find(doc, "r1"));
        compare(found.find(row => row.name === "baseUrl").value, "http://e");
        compare(found.find(row => row.name === "accessToken").value, "••••••");
        compare(found.find(row => row.name === "n").from, "One");
    }
}
