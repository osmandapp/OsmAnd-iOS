//
// Created by Skalii on 25.07.2022.
// Copyright (c) 2022 OsmAnd. All rights reserved.
//

#import "OAWeatherWebClient.h"

#define kTimeout 60.0 * 5.0 // 5 minutes

static const NSTimeInterval kMissingTileRetryInterval = 60.0;

OAWeatherRequestResult::OAWeatherRequestResult(const bool successful) : successful(successful)
{
}

OAWeatherRequestResult::~OAWeatherRequestResult()
{
}

bool OAWeatherRequestResult::isSuccessful() const
{
    return successful;
}


OAWeatherHttpRequestResult::OAWeatherHttpRequestResult(const bool successful, const unsigned int httpStatus) : successful(successful), httpStatusCode(httpStatus)
{
}

OAWeatherHttpRequestResult::~OAWeatherHttpRequestResult()
{
}

bool OAWeatherHttpRequestResult::isSuccessful() const
{
    return successful;
}

unsigned int OAWeatherHttpRequestResult::getHttpStatusCode() const
{
    return httpStatusCode;
}

OAWeatherWebClient::OAWeatherWebClient()
{
    _activeRequestsCounter = [[OAAtomicInteger alloc] initWithInteger:0];
    _missingTileRetryTimes = [[NSCache alloc] init];
    _missingTileRetryTimes.countLimit = 512;
    NSURLSessionConfiguration *sessionConfiguration = [NSURLSessionConfiguration defaultSessionConfiguration];
    sessionConfiguration.timeoutIntervalForRequest = 300.0;
    sessionConfiguration.timeoutIntervalForResource = 600.0;
    sessionConfiguration.HTTPMaximumConnectionsPerHost = 50;
    // downloads are awaited on core threads, also while the main thread waits for the core
    _urlSession = [NSURLSession sessionWithConfiguration:sessionConfiguration
                                                delegate:nil
                                           delegateQueue:nil];
}

OAWeatherWebClient::~OAWeatherWebClient()
{
}

QByteArray OAWeatherWebClient::downloadData(
        const QString& url,
        IWebClient::DataRequest& dataRequest,
        const QString& userAgent /* = QString()*/) const
{
    return QByteArray();
}

QString OAWeatherWebClient::downloadString(
        const QString& url,
        IWebClient::DataRequest& dataRequest) const
{
    return QString();
}

long long OAWeatherWebClient::downloadFile(
        const QString& url,
        const QString& fileName,
        const long long lastTime,
        IWebClient::DataRequest& dataRequest) const
{
    long long result = -1;
    BOOL success = false;
    if (url != nullptr && !url.isEmpty() && fileName != nullptr && !fileName.isEmpty())
    {
        NSString *tileURL = url.toNSString();
        if ([_missingTileRetryTimes objectForKey:tileURL].doubleValue > NSProcessInfo.processInfo.systemUptime)
        {
            dataRequest.requestResult.reset(new OAWeatherHttpRequestResult(false, 404));
            return result;
        }

        const auto failRequest = [&](unsigned int status)
        {
            if (status == 404)
                [_missingTileRetryTimes setObject:@(NSProcessInfo.processInfo.systemUptime + kMissingTileRetryInterval) forKey:tileURL];
            dataRequest.requestResult.reset(new OAWeatherHttpRequestResult(false, status));
            return -1LL;
        };

        long long lastModified = 0;
        NSMutableURLRequest *request =
                [NSMutableURLRequest requestWithURL:[NSURL URLWithString:tileURL]
                                    cachePolicy:NSURLRequestReloadIgnoringCacheData
                                    timeoutInterval:kTimeout];

        [request setHTTPMethod:@"HEAD"];
       
        unsigned int responseCode = 0;
        NSURLResponse __block *response = nil;
        NSError __block *error = nil;
        NSData __block *data = nil;

        dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
        NSURLSessionDataTask *task = [_urlSession dataTaskWithRequest:request completionHandler:^(NSData *_data, NSURLResponse *_response, NSError *_error)
                {
                    [NSNotificationCenter.defaultCenter postNotificationName:kOAWeatherWebClientNotificationKey object:@([_activeRequestsCounter decrementAndGet])];
                    response = _response;
                    error = _error;
                    dispatch_semaphore_signal(semaphore);
                }
        ];
        [NSNotificationCenter.defaultCenter postNotificationName:kOAWeatherWebClientNotificationKey object:@([_activeRequestsCounter incrementAndGet])];
        [task resume];

        if (dataRequest.queryController)
        {
            while (dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(100 * NSEC_PER_MSEC))))
            {
                if (dataRequest.queryController->isAborted())
                {
                    [task cancel];

                    dataRequest.requestResult.reset(new OAWeatherHttpRequestResult(false, responseCode));

                    return result;
                }
            }
        }
        else
            dispatch_semaphore_wait(semaphore, DISPATCH_TIME_FOREVER);

        if (error || ![response isKindOfClass:NSHTTPURLResponse.class])
            return failRequest(0);

        NSHTTPURLResponse *httpResponse = (NSHTTPURLResponse *)response;
        responseCode = (unsigned int)httpResponse.statusCode;
        if (responseCode >= 200 && responseCode < 300)
        {
            NSString *lastModification = [httpResponse valueForHTTPHeaderField:@"Last-Modified"];
            if (lastModification.length > 0)
            {
                NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
                formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
                [formatter setDateFormat:@"EEE, dd MMM yyyy HH:mm:ss zzz"];
                NSDate *dateTime = [formatter dateFromString:lastModification];
                lastModified = (long long) ([dateTime timeIntervalSince1970] * 1000);
            }
        }
        else if (responseCode != 405 && responseCode != 501)
            return failRequest(responseCode);
       
        if (lastModified > 0 && lastModified <= lastTime)
            return 0;

        request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:tileURL]
                                          cachePolicy:NSURLRequestReloadIgnoringCacheData
                                      timeoutInterval:kTimeout];
        
        responseCode = 0;
        response = nil;
        error = nil;

        semaphore = dispatch_semaphore_create(0);
        task = [_urlSession dataTaskWithRequest:request completionHandler:^(NSData *_data, NSURLResponse *_response, NSError *_error)
                {
                    [NSNotificationCenter.defaultCenter postNotificationName:kOAWeatherWebClientNotificationKey object:@([_activeRequestsCounter decrementAndGet])];
                    response = _response;
                    data = _data;
                    error = _error;
                    dispatch_semaphore_signal(semaphore);
                }
        ];
        
        [NSNotificationCenter.defaultCenter postNotificationName:kOAWeatherWebClientNotificationKey object:@([_activeRequestsCounter incrementAndGet])];
        [task resume];

        if (dataRequest.queryController)
        {
            while (dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(100 * NSEC_PER_MSEC))))
            {
                if (dataRequest.queryController->isAborted())
                {
                    [task cancel];

                    dataRequest.requestResult.reset(new OAWeatherHttpRequestResult(false, responseCode));

                    return result;
                }
            }
        }
        else
        {
            dispatch_semaphore_wait(semaphore, DISPATCH_TIME_FOREVER);
        }

        if (response && [response isKindOfClass:[NSHTTPURLResponse class]])
            responseCode = (unsigned int) ((NSHTTPURLResponse *) response).statusCode;

        if (error || responseCode < 200 || responseCode >= 300 || data.length == 0)
            return failRequest(responseCode);

        NSString *name = fileName.toNSString();
        NSFileManager *manager = [NSFileManager defaultManager];
        if (![manager fileExistsAtPath:[name stringByDeletingLastPathComponent]])
            success = [manager createDirectoryAtPath:[name stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
        else
            success = YES;

        if (success)
            success = [data writeToFile:name atomically:YES];
        data = nil;

        dataRequest.requestResult.reset(new OAWeatherHttpRequestResult(success, responseCode));

        if (success)
            result = lastModified > 0 ? lastModified : 1;
    }
    return result;
}
