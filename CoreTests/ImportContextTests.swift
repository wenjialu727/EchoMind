import XCTest
import EchoCore

final class ImportContextTests: XCTestCase {
    func testTextEncodingsAndLimits() throws {
        let text = "Hi, résumé.\r\nIt’s cold."
        for (bom,encoding): ([UInt8],String.Encoding) in [([0xef,0xbb,0xbf],.utf8),([0xff,0xfe],.utf16LittleEndian),
                                                         ([0xfe,0xff],.utf16BigEndian),([],.utf8)] {
            let data = Data(bom) + (try XCTUnwrap(text.data(using:encoding)))
            XCTAssertEqual(try TextImport.decode(data),text)
        }
        for invalid in [Data(),Data([0,65]),Data([0xff,0xfe,1]),Data([0xc3,0x28]),
                        Data(repeating:65,count:20001),Data(repeating:65,count:TextImport.limit+1)] {
            XCTAssertThrowsError(try TextImport.decode(invalid))
        }
    }

    func testOldDataAndAtomicImport() throws {
        let data = Data(#"{"schema":1,"versions":[{"id":"v","document":"d","number":1,"title":"Old","body":"Read.","created":1}],"marks":[],"attempts":[]}"#.utf8)
        var book = try JSONDecoder().decode(Notebook.self,from:data)
        XCTAssertNil(book.latest.first?.origin)
        XCTAssertThrowsError(try book.imported(title:"",raw:"A word.",corrected:"",kind:.image))
        XCTAssertEqual(book.versions.count,1)
        let item = try book.imported(title:"",raw:"A worcl.",corrected:"A word.",kind:.image)
        XCTAssertEqual(item.number,2)
        XCTAssertEqual(item.origin,.image)
        XCTAssertEqual(book.history(item.document).map(\.body),["A word.","A worcl."])
        XCTAssertEqual(try book.imported(title:"",raw:"Rain",corrected:"Rain",kind:.txt).number,1)
    }

    func testOnlySelectionAndSentenceAreSent() throws {
        let source = try SourceAnchor(revision:"not-sent",sentence:"private",text:"🗺 bank or bank?",surface:"bank",occurrence:1)
        let req = ContextRequest(source)
        let json = try JSONSerialization.jsonObject(with:JSONEncoder().encode(req)) as? [String:Any]
        XCTAssertEqual(json?.count,4)
        XCTAssertEqual(json?["term"] as? String,"bank")
        XCTAssertEqual(json?["start"] as? Int,"🗺 bank or ".utf16.count)
        XCTAssertNil(json?["revision"])
        let line = ContextRequest(sentence:source.snapshot)
        let trans = try JSONSerialization.jsonObject(with:JSONEncoder().encode(line)) as? [String:Any]
        XCTAssertEqual(trans?.count,2)
        let good = Data(#"{"status":"matched","choice":"bank.shore","gloss":"河岸","reason":"有水","translation":"河岸还是银行？","model":"test"}"#.utf8)
        XCTAssertEqual(try ContextReply.checked(good,for:req,allowed:["bank.shore"]).choice,"bank.shore")
        XCTAssertThrowsError(try ContextReply.checked(good,for:req,allowed:["bank.finance"]))
        XCTAssertThrowsError(try ContextReply.checked(good,for:line,allowed:[]))
        XCTAssertThrowsError(try ContextReply.checked(Data(repeating:0,count:16000),for:req,allowed:[]))
    }

    private func checkedReply(_ gloss: String, id: String? = nil,
                              options: [(String,String)], reason: String = "句中有线索") throws -> ContextReply {
        let anchor = try SourceAnchor(revision:"v",sentence:"0",text:"The police dropped the charge.",
                                      surface:"charge",occurrence:0)
        let entries = options.map { ["id":$0.0,"meaning":$0.1,"term":"charge","clue":"","part":"释"] }
        let senses = try JSONDecoder().decode([Sense].self,from:JSONSerialization.data(withJSONObject:entries))
        var obj = ["status":id == nil ? "suggested" : "matched","gloss":gloss,"reason":reason,
                   "translation":"警察撤销了指控。","model":"older-bridge"]
        obj["choice"] = id
        return try ContextReply.checked(JSONSerialization.data(withJSONObject:obj),
                                        for:ContextRequest(anchor),options:senses)
    }

    func testContradictorySuggestionsFromOlderBridgeCannotBeApplied() throws {
        let options = [("charge.price","收费"),("charge.power","给……充电")]
        let denial = "charge在这里是“控诉”或“指控”的意思，而不是“收费”或“给……充电”的意思。"
        for reply in [try checkedReply("给……充电",options:options,reason:denial),
                      try checkedReply(" “给...充电” 。",id:"charge.price",options:options),
                      try checkedReply("收费",id:"charge.power",options:options),
                      try checkedReply("应对",id:"one",options:[("one","地址"),("two","处理，应对")])] {
            XCTAssertEqual(reply.status,"uncertain")
            XCTAssertNotNil(reply.reason)
            XCTAssertNil(reply.gloss)
            XCTAssertNil(reply.choice)
            XCTAssertNil(reply.translation)
        }
    }

    func testParaphrasesAndUnsentGlossesRemainEditable() throws {
        let options = [("charge.price","收费"),("charge.power","给……充电"),("personal.1","指控")]
        XCTAssertEqual(try checkedReply("指控",options:options).status,"suggested")
        XCTAssertThrowsError(try checkedReply("指控",id:"personal.1",options:options))
        XCTAssertThrowsError(try checkedReply("收费",id:"unknown",options:options))
        XCTAssertEqual(try checkedReply("收取费用",id:"charge.price",options:options).choice,"charge.price")
        XCTAssertEqual(try checkedReply("免费充电",id:"charge.power",options:options).status,"matched")
        XCTAssertEqual(try checkedReply("费用",id:"one",options:[("one","费用，收费"),("two","指控，费用")]).choice,"one")
        let truncated = (1...7).map { ("dict.1.\($0)","第\($0)义") }
        for i in [6,7] {
            XCTAssertEqual(try checkedReply("第\(i)义",options:truncated).status,"suggested")
        }
        let long = String(repeating:"甲",count:86)
        XCTAssertEqual(try checkedReply(long,options:[("long",long)]).status,"suggested")
        XCTAssertEqual(try checkedReply("补充释义",options:[]).status,"suggested")
    }

    func testTransportRestrictions() throws {
        XCTAssertEqual(try ContextClient.endpoint(ContextClient.local).absoluteString,"http://127.0.0.1:8765/v1/context")
        XCTAssertNoThrow(try ContextClient.endpoint("https://example.org"))
        for address in ["http://example.org","file:///test","https://user@example.org",
                        "http://localhost.evil","https://example.org/?query=1","http://127.0.0.1@remote.example"] {
            XCTAssertThrowsError(try ContextClient.endpoint(address))
        }
    }

    func testBrokenIndexFailsClosed() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:tmp) }
        try Data("EM01".utf8).write(to:tmp)
        XCTAssertThrowsError(try Lexicon(url:tmp))
    }

    func testProductionIndex() throws {
        func resource(_ name: String,_ ext: String) throws -> URL {
            #if os(iOS)
            return try XCTUnwrap(Bundle.main.url(forResource:name,withExtension:ext))
            #else
            return URL(fileURLWithPath:"Resources/" + name + "." + ext)
            #endif
        }
        let lex = try Lexicon(url:resource("English","elex"))
        let dict = try Reading(data:Data(contentsOf:resource("Starter","json")),
                               supplement:Data(contentsOf:resource("Learning","json")),lexicon:lex)
        XCTAssertGreaterThan(lex.count,500000)
        for key in ["résumé","cliché","leaves","went","taking off","lantern","smartphone","high-tech","look after","climate change"] {
            XCTAssertFalse(dict.lookup(key).isEmpty,key)
        }
        XCTAssertTrue(dict.lookup("qzxvplorn").isEmpty)
        XCTAssertEqual(dict.lookup("bank").count,2)
        XCTAssertEqual(dict.lookup("at the end of the day").count,2)
        XCTAssertEqual(dict.lookup("generative AI").first?.meaning,"生成式人工智能")
        XCTAssertEqual(dict.lookup("took off").first?.meaning,"起飞")
        XCTAssertEqual(dict.lookup("lantern").first?.id,"dict.1.lantern.lantern.0")
        XCTAssertTrue(dict.lookup("running").contains { $0.meaning == "经营，管理" })
        XCTAssertEqual(lex.entries("went").first?.word,"go")
        XCTAssertEqual(lex.entries("does").first?.word,"do")
        XCTAssertEqual(lex.entries("was").first?.word,"be")
        XCTAssertTrue(lex.entries("airport").first?.usage?.lowercased().contains("airport") == true)
        var book = Notebook()
        let v = try book.save(title:"",body:"The plane took off. A lantern fell.")
        let phrase = try v.sentences[0].select(in:v.id,from:2,to:3)
        try book.confirm("form.took off.take-off.flight",at:phrase,using:dict)
        let word = try v.sentences[1].select(in:v.id,from:1,to:1)
        let id = try XCTUnwrap(dict.lookup(word.selected).first?.id)
        try book.confirm(id,at:word,using:dict)
        XCTAssertTrue(try book.question(for:id,using:dict,on:Date()).recall)
        XCTAssertEqual(book.at(phrase)?.sense.meaning,"起飞")
    }
}
