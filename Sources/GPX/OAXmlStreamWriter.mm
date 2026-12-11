//
//  OAXmlStreamWriter.m
//  OsmAnd Maps
//
//  Created by Alexey K on 14.06.2024.
//  Copyright © 2024 OsmAnd. All rights reserved.
//

#import "OAXmlStreamWriter.h"
#include <QFile>
#include <QBuffer>
#include <QString>
#include <QIODevice>
#include <QScopedValueRollback>
#include <QStack>
#include <QXmlStreamWriter>
#include <cstring>

NSString * const OAXmlStreamWriterErrorDomain = @"OAXmlStreamWriterError";

namespace {
// Match Android's XML line endings without buffering an entire GPX file.
class OAXmlOutputDevice : public QIODevice
{
public:
    bool formatLineEndings = true;

    void setOutput(QIODevice *output)
    {
        close();
        _output = output;
        _previousWasCR = false;
        open(QIODevice::WriteOnly);
    }

    bool isSequential() const override { return true; }

protected:
    qint64 readData(char *, qint64) override { return -1; }

    qint64 writeData(const char *data, qint64 length) override
    {
        if (length == 0)
            return 0;
        if (!formatLineEndings || !std::memchr(data, '\n', static_cast<size_t>(length)))
        {
            _previousWasCR = data[length - 1] == '\r';
            return _output->write(data, length);
        }
        QByteArray formatted;
        for (qint64 i = 0; i < length; i++)
        {
            if (data[i] == '\n' && !_previousWasCR)
                formatted.append('\r');
            formatted.append(data[i]);
            _previousWasCR = data[i] == '\r';
        }
        qint64 written = 0;
        while (written < formatted.size())
        {
            qint64 count = _output->write(formatted.constData() + written, formatted.size() - written);
            if (count <= 0)
            {
                setErrorString(_output->errorString());
                return -1;
            }
            written += count;
        }
        return length;
    }

private:
    QIODevice *_output = nullptr;
    bool _previousWasCR = false;
};
}

@implementation OAXmlStreamWriter
{
    QXmlStreamWriter _writer;
    OAXmlOutputDevice _outputDevice;
    
    QFile _file;
    QByteArray _data;
    QBuffer _buffer;
    id<OASOutputStreamAPI> _output;

    NSMutableArray<NSString *> *_tags;
}

- (instancetype)init
{
    self = [super init];
    if (self)
    {
        _writer.setAutoFormatting(true);
        _writer.setAutoFormattingIndent(2);
        _tags = [NSMutableArray array];
    }
    return self;
}

- (BOOL)hasError __attribute__((swift_name("hasError()")))
{
    return _writer.hasError();
}

- (BOOL)setFeatureName:(NSString *)name state:(BOOL)state error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("setFeature(name:state:)")))
{
    return YES; // Not implemented
}

- (BOOL)getFeatureName:(NSString *)name error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("getFeature(name_:)"))) __attribute__((swift_error(nonnull_error)))
{
    return YES; // Not implemented
}

- (BOOL)setPropertyName:(NSString *)name value:(id _Nullable)value error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("setProperty(name:value:)")))
{
    return YES; // Not implemented
}

- (id _Nullable)getPropertyName:(NSString *)name error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("getProperty(name_:)"))) __attribute__((swift_error(nonnull_error)))
{
    return nil; // Not implemented
}

- (BOOL)setOutputFilePath:(NSString *)filePath error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("setOutput(filePath:)")))
{
    if (_file.isOpen())
        _file.close();

    _file.setFileName(QString::fromNSString(filePath));
    if (!_file.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text))
        return NO;

    _outputDevice.setOutput(&_file);
    _writer.setDevice(&_outputDevice);
    return YES;
}

- (BOOL)setOutputOutput:(id<OASOutputStreamAPI>)output error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("setOutput(output:)")));
{
    _output = output;
    _data.clear();
    _buffer.setBuffer(&_data);
    if (!_buffer.open(QIODevice::WriteOnly))
        return NO;

    _outputDevice.setOutput(&_buffer);
    _writer.setDevice(&_outputDevice);
    return YES;
}

- (BOOL)startDocumentEncoding:(NSString * _Nullable)encoding standalone:(OASBoolean * _Nullable)standalone error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("startDocument(encoding:standalone:)")))
{
    _writer.writeStartDocument(QStringLiteral("1.0"), true);
    return YES;
}

- (BOOL)endDocumentAndReturnError:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("endDocument()")))
{
    _writer.writeEndDocument();
    return [self flushAndReturnError:error];
}

- (BOOL)setPrefixPrefix:(NSString *)prefix namespace:(NSString *)namespace_ error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("setPrefix(prefix:namespace:)")))
{
    return YES; // Not implemented
}

- (NSString * _Nullable)getPrefixNamespace:(NSString *)namespace_ generatePrefix:(BOOL)generatePrefix error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("getPrefix(namespace:generatePrefix:)"))) __attribute__((swift_error(nonnull_error)))
{
    return nil; // Not implemented
}

- (int32_t)getDepth __attribute__((swift_name("getDepth()")))
{
    return -1; // Not implemented
}

- (NSString * _Nullable)getNamespace __attribute__((swift_name("getNamespace()")))
{
    return nil; // Not implemented
}

- (NSString * _Nullable)getName __attribute__((swift_name("getName()")))
{
    return _tags.lastObject;
}

- (BOOL)startTagNamespace:(NSString * _Nullable)namespace_ name:(NSString *)name error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("startTag(namespace:name:)")))
{
    [_tags addObject:name];
    _writer.writeStartElement(QString::fromNSString(namespace_), QString::fromNSString(name));
    return YES;
}

- (BOOL)attributeNamespace:(NSString * _Nullable)namespace_ name:(NSString *)name value:(NSString *)value error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("attribute(namespace:name:value:)")))
{
    _writer.writeAttribute(QString::fromNSString(namespace_), QString::fromNSString(name), QString::fromNSString(value));
    return YES;
}

- (BOOL)endTagNamespace:(NSString * _Nullable)namespace_ name:(NSString *)name error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("endTag(namespace:name:)")))
{
    [_tags removeLastObject];
    _writer.writeEndElement();
    return YES;
}

- (BOOL)textText:(NSString *)text error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("text(text:)")))
{
    QScopedValueRollback<bool> preserveLineEndings(_outputDevice.formatLineEndings, false);
    _writer.writeCharacters(QString::fromNSString(text));
    return YES;
}

- (BOOL)textBuf:(OASKotlinCharArray *)buf start:(int32_t)start len:(int32_t)len error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("text(buf:start:len:)")))
{
    return YES; // Not implemented
}

- (BOOL)cdsectText:(NSString *)text error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("cdsect(text:)")))
{
    QScopedValueRollback<bool> preserveLineEndings(_outputDevice.formatLineEndings, false);
    _writer.writeCDATA(QString::fromNSString(text));
    return YES;
}

- (BOOL)entityRefText:(NSString *)text error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("entityRef(text:)")))
{
    _writer.writeEntityReference(QString::fromNSString(text));
    return YES;
}

- (BOOL)processingInstructionText:(NSString *)text error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("processingInstruction(text:)")))
{
    _writer.writeProcessingInstruction(QString::fromNSString(text));
    return YES;
}

- (BOOL)commentText:(NSString *)text error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("comment(text:)")))
{
    _writer.writeComment(QString::fromNSString(text));
    return YES;
}

- (BOOL)docdeclText:(NSString *)text error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("docdecl(text:)")))
{
    _writer.writeDTD(QString::fromNSString(text));
    return YES;
}

- (BOOL)ignorableWhitespaceText:(NSString *)text error:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("ignorableWhitespace(text:)")))
{
    return YES; // Not implemented
}

- (BOOL)flushAndReturnError:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("flush()")))
{
    if (_output)
    {
        _buffer.close();

        const void *data = _data.constData();
        uint32_t length = _data.size();

        int32_t bytesWritten = 0;
        uint32_t totalBytesWritten = 0;

        while (totalBytesWritten < length)
        {
            bytesWritten = [_output writeBuffer:(void *)((const uint8_t *)data + totalBytesWritten)
                               maxLength:length - totalBytesWritten error:nil];
            if (bytesWritten == -1)
            {
                NSLog(@"Error writing to output stream");
                break;
            }
            totalBytesWritten += bytesWritten;
        }

        if (totalBytesWritten == length)
        {
            [_output flushAndReturnError:nil];

            _data.clear();
            _buffer.setBuffer(&_data);
            if (!_buffer.open(QIODevice::WriteOnly))
                return NO;

            return YES;
        }
        else
        {
            NSLog(@"Could not write all data to output stream");
            return NO;
        }
    }

    return YES;
}

- (BOOL)closeAndReturnError:(NSError * _Nullable * _Nullable)error __attribute__((swift_name("close_()")))
{
    if ([self flushAndReturnError:nil])
    {
        if (_file.isOpen())
            _file.close();
     
        return YES;
    }
    return NO;
}

@end
