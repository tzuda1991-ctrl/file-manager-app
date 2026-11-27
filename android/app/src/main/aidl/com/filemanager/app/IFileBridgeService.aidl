package com.filemanager.app;

interface IFileBridgeService {
    void destroy() = 16777114;
    void exit() = 1;
    int fetchUid() = 2;
    String listDirPage(String path, boolean showHidden, int offset, int limit) = 3;
    String statPath(String path) = 4;
    boolean exists(String path) = 5;
    boolean isDirectory(String path) = 6;
    boolean mkdirs(String path) = 7;
    boolean deletePath(String path) = 8;
    boolean renamePath(String oldPath, String newPath) = 9;
    boolean copyPath(String srcPath, String destPath) = 10;
    boolean movePath(String srcPath, String destPath) = 11;
    String searchFiles(String basePath, String query, boolean recursive, int limit) = 12;
    String zipPaths(String srcPathsJson, String destZipPath) = 13;
    String unzipFile(String zipPath, String destDirPath) = 14;
    String listZipEntries(String zipPath) = 15;
    String extractZipEntries(String zipPath, String entryNamesJson, String destDirPath) = 16;
    String computeFolderStats(String path) = 17;
    String readHexChunk(String path, long offset, int length) = 18;
}
